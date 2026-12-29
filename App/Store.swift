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
    @Published var busy = false
    @Published var progress = ""
    @Published var error: String?
    @Published var home: Coordinate

    static let defaultHome = Coordinate(lat: 54.749, lon: 23.49)

    private let client = F5LENClient()
    private var task: Task<Void, Never>?

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: "homeLat") != nil, d.object(forKey: "homeLon") != nil {
            home = Coordinate(lat: d.double(forKey: "homeLat"), lon: d.double(forKey: "homeLon"))
        } else {
            home = Self.defaultHome
        }
        if let data = try? Data(contentsOf: Self.cacheURL),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = saved
        }
    }

    static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("prognoze.json")
    }

    func setHome(_ c: Coordinate) {
        home = c
        UserDefaults.standard.set(c.lat, forKey: "homeLat")
        UserDefaults.standard.set(c.lon, forKey: "homeLon")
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
    var bestTimes: [StepAnalysis] {
        let good = upcoming.filter { ($0.best?.level ?? TropoLevel.none) > TropoLevel.none }
        return Array(good.sorted { $0.score > $1.score }.prefix(5)).sorted { $0.step.time < $1.step.time }
    }

    func say(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    func refresh() {
        task?.cancel()
        let home = self.home
        busy = true
        error = nil
        progress = "Jungiuosi prie F5LEN."
        task = Task { [weak self] in
            await self?.load(home: home)
        }
    }

    private func load(home: Coordinate) async {
        do {
            let steps = try await client.steps()
            let first = try await client.layout(file: steps[0].file)
            var done: [StepAnalysis] = []
            var failed = 0
            for (i, step) in steps.enumerated() {
                if Task.isCancelled { return }
                progress = "Siunčiu \(i + 1) iš \(steps.count)."
                do {
                    let w = try await client.window(for: step, around: home, layout: first.layout, total: first.total)
                    let a = await Task.detached(priority: .userInitiated) {
                        Analyzer.analyze(step: step, window: w, home: home, places: Places.all)
                    }.value
                    done.append(a)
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
                error = "Nepavyko atsisiųsti \(failed) iš \(steps.count) prognozės žingsnių."
            }
            var spoken = "Prognozė atnaujinta."
            if let c = current { spoken += " " + Wording.headline(c) }
            say(spoken)
        } catch {
            if Task.isCancelled { return }
            busy = false
            progress = ""
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            self.error = "Atnaujinti nepavyko. \(text)"
            say(self.error ?? "")
        }
    }
}
