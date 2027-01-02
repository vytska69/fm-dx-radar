import Foundation
import SwiftUI
import UIKit
import DXCore

struct Snapshot: Codable {
    var fetched: Date
    var home: Coordinate
    var steps: [StepAnalysis]
}

@MainActor
final class Store: ObservableObject {
    @Published var snapshot: Snapshot?
    /// The same analysis made from the fine MEPS model, for the nearer surroundings
    @Published var near: Snapshot?
    @Published var nearNote: String?
    @Published var nearBusy = false
    private var nearTried: Date?
    /// The same analysis made from the Hepburn maps
    @Published var hepburn: Snapshot?
    @Published var hepburnNote: String?
    /// What the last Hepburn download did, for finding faults
    @Published var hepburnLog = "Hepburn dar nebuvo siunčiamas."
    @Published var hepburnBusy = false
    @Published var busy = false
    @Published var progress = ""
    @Published var error: String?
    @Published var home: Coordinate
    /// Take the place from the phone on every refresh
    @Published var useLocation: Bool
    @Published var locationNote: String?

    static let defaultHome = Coordinate(lat: 54.749, lon: 23.49)

    private let client = F5LENClient()
    private var task: Task<Void, Never>?
    private let locator = Locator()

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: "homeLat") != nil, d.object(forKey: "homeLon") != nil {
            home = Coordinate(lat: d.double(forKey: "homeLat"), lon: d.double(forKey: "homeLon"))
        } else {
            home = Self.defaultHome
        }
        useLocation = d.object(forKey: "useLocation") == nil ? true : d.bool(forKey: "useLocation")
        if let data = try? Data(contentsOf: Self.cacheURL),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = saved
        }
        if let data = try? Data(contentsOf: Self.hepburnURL),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            hepburn = saved
        }
        if let data = try? Data(contentsOf: Self.nearURL),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            near = saved
        }
    }

    static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("prognoze.json")
    }

    private func saveHome(_ c: Coordinate) {
        home = c
        UserDefaults.standard.set(c.lat, forKey: "homeLat")
        UserDefaults.standard.set(c.lon, forKey: "homeLon")
    }

    /// A place typed in by hand; turns the phone's own location off
    static var hepburnURL: URL {
        cacheURL.deletingLastPathComponent().appendingPathComponent("hepburn.json")
    }

    static var nearURL: URL {
        cacheURL.deletingLastPathComponent().appendingPathComponent("meps.json")
    }

    /// Downloads the fine forecast; never throws, says what went wrong in `nearNote`
    private func loadNear(home: Coordinate) async {
        nearBusy = true
        nearTried = Date()
        defer { nearBusy = false }
        nearNote = nil
        progress = "Jungiuosi prie MET Norway."
        if let s = near, Geo.distanceKm(s.home, home) > 30 {
            near = nil
            try? FileManager.default.removeItem(at: Self.nearURL)
        }
        guard let window = MepsWindow(around: home) else {
            nearNote = "MET Norway prognozė tavo vietos neapima."
            return
        }
        let client = MepsClient()
        // what is saved stays for the times that can not be downloaded now
        let saved = upcoming(near)
        var done: [StepAnalysis] = []
        var problem: Error?
        var wanted = 0
        do {
            let runs = try await client.runs()
            // the newest run may still be on its way to the server, so older ones fill the gaps
            search: for steps in runs.prefix(3) {
                wanted = max(wanted, steps.count)
                var failedInRow = 0
                for s in steps where !done.contains(where: { $0.step.time == s.time }) {
                    if Task.isCancelled { return }
                    progress = "MET Norway prognozė \(done.count + 1) iš \(wanted)."
                    do {
                        let field = try await client.field(s, window: window)
                        // the name depends on the time only, so that a row stays the same row in the next run
                        let step = ForecastStep(file: "meps \(Int(s.time.timeIntervalSince1970))", time: s.time)
                        var a = await Task.detached(priority: .userInitiated) {
                            Analyzer.analyze(step: step, window: field, home: home, places: Places.all,
                                             scale: MepsField.thresholds, maxReachKm: MepsField.reachKm)
                        }.value
                        // the map ends about 460 km from home, a peak of 1000 km would promise too much
                        a.peak = nil
                        done.append(a)
                        failedInRow = 0
                    } catch {
                        problem = error
                        // without a connection an older run fails as well
                        if error is URLError { break search }
                        failedInRow += 1
                        if failedInRow == 2 { break }
                    }
                }
                if done.count >= wanted, wanted > 0 { break }
            }
        } catch {
            problem = error
        }
        if Task.isCancelled { return }
        guard !done.isEmpty else {
            let e = problem ?? MepsError.noRun
            let text = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            nearNote = "MET Norway prognozės atnaujinti nepavyko. \(text)"
            return
        }
        if done.count < wanted {
            let kept = saved.filter { old in !done.contains(where: { $0.step.time == old.step.time }) }
            nearNote = "MET Norway: nepavyko atsisiųsti \(wanted - done.count) iš \(wanted) žingsnių."
            if !kept.isEmpty { nearNote? += " Jiems palikti ankstesni duomenys." }
            done += kept
        }
        let fresh = Snapshot(fetched: Date(), home: home, steps: done.sorted { $0.step.time < $1.step.time })
        near = fresh
        if let data = try? JSONEncoder().encode(fresh) {
            try? data.write(to: Self.nearURL, options: .atomic)
        }
    }

    /// The state of the main forecast for speech: first what went wrong, then what it says and how old it is
    private func nearSpoken() -> String {
        var parts: [String] = []
        if let n = nearNote { parts.append(n) }
        if let s = near, let a = current(s) {
            let old = Date().timeIntervalSince(s.fetched) > 900 ? ", duomenys atsisiųsti \(Wording.age(since: s.fetched))" : ""
            parts.append("MET Norway\(old): \(Wording.headline(a))")
        }
        return parts.joined(separator: " ")
    }

    func upcoming(_ s: Snapshot?) -> [StepAnalysis] {
        guard let s = s else { return [] }
        let limit = Date().addingTimeInterval(-1.5 * 3600)
        return s.steps.filter { $0.step.time >= limit }.sorted { $0.step.time < $1.step.time }
    }

    func current(_ s: Snapshot?) -> StepAnalysis? {
        let now = Date()
        return upcoming(s).min { abs($0.step.time.timeIntervalSince(now)) < abs($1.step.time.timeIntervalSince(now)) }
    }

    /// Downloads the Hepburn maps one by one and reads them; never throws, says what went wrong in `hepburnNote`
    private func loadHepburn(home: Coordinate) async {
        hepburnBusy = true
        defer { hepburnBusy = false }
        await fetchHepburn(home: home)
    }

    private func fetchHepburn(home: Coordinate) async {
        hepburnNote = nil
        hepburnLog = "Hepburn siunčiamas."
        var firstTitle = ""
        if let s = hepburn, Geo.distanceKm(s.home, home) > 30 {
            hepburn = nil
            try? FileManager.default.removeItem(at: Self.hepburnURL)
        }
        guard (41.0 ... 70.0).contains(home.lat), (14.0 ... 67.0).contains(home.lon) else {
            hepburnNote = "Hepburn Rytų Europos žemėlapis tavo vietos neapima."
            hepburnLog = hepburnNote ?? ""
            return
        }
        var done: [StepAnalysis] = []
        var failed = 0
        var unread = 0
        let hours = HepburnMap.hours
        for (i, hour) in hours.enumerated() {
            if Task.isCancelled { return }
            progress = "Hepburn žemėlapis \(i + 1) iš \(hours.count)."
            do {
                var request = URLRequest(url: HepburnMap.url(hour: hour), cachePolicy: .reloadIgnoringLocalCacheData,
                                         timeoutInterval: 60)
                request.setValue("image/png,image/*", forHTTPHeaderField: "Accept")
                let (data, _) = try await URLSession.shared.data(for: request)
                let file = HepburnMap.file(hour: hour)
                let read: (StepAnalysis?, String) = try await Task.detached(priority: .userInitiated) {
                    let decoded = try HepburnImage.decode(data)
                    guard let time = HepburnMap.validTime(title: decoded.title) else { return (nil, decoded.title) }
                    let a = Analyzer.analyze(step: ForecastStep(file: file, time: time), window: decoded.map, home: home,
                                             places: Places.all, scale: HepburnMap.thresholds)
                    return (a, decoded.title)
                }.value
                if i == 0 { firstTitle = read.1 }
                if let a = read.0 {
                    if !done.contains(where: { $0.step.time == a.step.time }) { done.append(a) }
                } else {
                    unread += 1
                }
            } catch let e as HepburnError {
                // the very first answer tells whether the site lets the phone in at all
                if i == 0 {
                    hepburnNote = e.errorDescription
                    hepburnLog = hepburnNote ?? ""
                    return
                }
                failed += 1
            } catch {
                if i == 0 {
                    hepburnNote = "Hepburn žemėlapio atsisiųsti nepavyko. \(error.localizedDescription)"
                    hepburnLog = hepburnNote ?? ""
                    return
                }
                failed += 1
            }
        }
        if Task.isCancelled { return }
        let title = firstTitle.isEmpty ? "antraštėje teksto neradau" : "pirmo žemėlapio antraštė: \(firstTitle)"
        hepburnLog = "Hepburn: žemėlapių \(hours.count), perskaityta \(done.count), be laiko \(unread), nepavyko \(failed), \(title)."
        guard !done.isEmpty else {
            hepburnNote = "Hepburn žemėlapiai atsisiųsti, bet nepavyko perskaityti jų laiko."
            return
        }
        let left = done.filter { $0.step.time >= Date().addingTimeInterval(-1.5 * 3600) }.count
        if left == 0 {
            hepburnNote = "Hepburn žemėlapiai perskaityti, bet visų jų laikas jau praėjęs."
        }
        let fresh = Snapshot(fetched: Date(), home: home, steps: done)
        hepburn = fresh
        if let data = try? JSONEncoder().encode(fresh) {
            try? data.write(to: Self.hepburnURL, options: .atomic)
        }
        if failed + unread > 0, left > 0 {
            hepburnNote = "Hepburn: nepavyko perskaityti \(failed + unread) iš \(hours.count) žemėlapių."
        }
    }

    func setHome(_ c: Coordinate) {
        saveHome(c)
        setUseLocation(false)
    }

    func setUseLocation(_ on: Bool) {
        useLocation = on
        UserDefaults.standard.set(on, forKey: "useLocation")
        refresh()
    }

    /// Steps that have not passed yet, plus the one that is on now
    var upcoming: [StepAnalysis] {
        guard let s = snapshot else { return [] }
        let limit = Date().addingTimeInterval(-1.5 * 3600)
        return s.steps.filter { $0.step.time >= limit }
    }

    var current: StepAnalysis? {
        let now = Date()
        return upcoming.min { abs($0.step.time.timeIntervalSince(now)) < abs($1.step.time.timeIntervalSince(now)) }
    }

    /// The best five steps that show any enhancement
    var bestTimes: [StepAnalysis] { best(of: upcoming) }

    var nearBestTimes: [StepAnalysis] { best(of: upcoming(near)) }

    private func best(of steps: [StepAnalysis]) -> [StepAnalysis] {
        let good = steps.filter { ($0.best?.level ?? TropoLevel.none) > TropoLevel.none }
        return Array(good.sorted { $0.score > $1.score }.prefix(5)).sorted { $0.step.time < $1.step.time }
    }

    func say(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// Refreshes when the data is old or belongs to another place; otherwise only re-reads the clock
    func wake() {
        if busy { return }
        // a source that fails is asked again on its own at most each quarter of an hour
        let recently = nearTried.map { Date().timeIntervalSince($0) < 900 } ?? false
        if recently {
            objectWillChange.send()
            return
        }
        let nearAge = near.map { Date().timeIntervalSince($0.fetched) } ?? Double.infinity
        let nearOld = MepsWindow(around: home) != nil && (nearAge > 3 * 3600 || upcoming(near).isEmpty)
        let old = nearOld || (snapshot.map { $0.steps.contains { $0.sites == nil } || Date().timeIntervalSince($0.fetched) > 3 * 3600 || Geo.distanceKm($0.home, home) > 30 } ?? true)
        if old { refresh() } else { objectWillChange.send() }
    }

    func refresh() {
        let previous = task
        previous?.cancel()
        busy = true
        error = nil
        locationNote = nil
        say("Atnaujinu prognozę.")
        task = Task { [weak self] in
            // the cancelled one must not clear the flags of this one
            await previous?.value
            if Task.isCancelled { return }
            await self?.load()
        }
    }

    private func load() async {
        if useLocation {
            progress = "Nustatau vietą."
            let c = await locator.current()
            if Task.isCancelled { return }
            if let c, abs(c.lat) <= 69 {
                saveHome(Coordinate(lat: (c.lat * 100).rounded() / 100, lon: (c.lon * 100).rounded() / 100))
            } else if locator.refused {
                locationNote = "Vietos naudoti neleidai, todėl skaičiuoju išsaugotai vietai. Leidimą gali įjungti telefono nustatymuose."
            } else {
                locationNote = "Vietos nustatyti nepavyko, todėl skaičiuoju išsaugotai vietai."
            }
        }
        let home = self.home
        // what is on screen was worked out for another place
        if let s = snapshot, Geo.distanceKm(s.home, home) > 30 {
            snapshot = nil
            try? FileManager.default.removeItem(at: Self.cacheURL)
        }
        await loadNear(home: home)
        if Task.isCancelled { return }
        let first = nearSpoken()
        if !first.isEmpty { say(first) }
        await loadHepburn(home: home)
        if Task.isCancelled { return }
        progress = "Jungiuosi prie F5LEN."
        do {
            let steps = try await client.steps()
            let first = try await client.layout(file: steps[0].file)
            var done: [StepAnalysis] = []
            var failed = 0
            for (i, step) in steps.enumerated() {
                if Task.isCancelled { return }
                progress = "F5LEN prognozė \(i + 1) iš \(steps.count)."
                if (i + 1) % 10 == 0 { say(progress) }
                do {
                    let w = try await client.window(for: step, around: home, layout: first.layout, total: first.total,
                                                    reference: first.modified)
                    let a = await Task.detached(priority: .userInitiated) {
                        Analyzer.analyze(step: step, window: w, home: home, places: Places.all)
                    }.value
                    done.append(a)
                } catch F5LENError.stale {
                    // a leftover of an older run under a name the page still lists
                } catch {
                    failed += 1
                }
            }
            if Task.isCancelled { return }
            guard !done.isEmpty else { throw F5LENError.noSteps }
            let fresh = Snapshot(fetched: Date(), home: home, steps: done)
            snapshot = fresh
            if let data = try? JSONEncoder().encode(fresh) {
                try? data.write(to: Self.cacheURL, options: .atomic)
            }
            busy = false
            progress = ""
            if failed > 0 {
                error = "F5LEN: nepavyko atsisiųsti \(failed) iš \(steps.count) žingsnių."
            }
            var spoken = "Atnaujinimas baigtas."
            spoken += " " + nearSpoken()
            if let c = current { spoken += " F5LEN: " + Wording.headline(c) }
            if let h = current(hepburn) { spoken += " Hepburn: " + Wording.headline(h) }
            if let n = hepburnNote { spoken += " " + n }
            if let n = locationNote { spoken += " " + n }
            if let e = error { spoken += " " + e }
            say(spoken)
        } catch {
            if Task.isCancelled { return }
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            self.error = "F5LEN atnaujinti nepavyko. \(text)"
            busy = false
            progress = ""
            var spoken = self.error ?? ""
            spoken += " " + nearSpoken()
            if let h = current(hepburn) { spoken += " Hepburn: " + Wording.headline(h) }
            if let n = hepburnNote { spoken += " " + n }
            say(spoken)
        }
    }
}
