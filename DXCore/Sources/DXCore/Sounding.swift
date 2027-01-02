import Foundation

/// A weather balloon station
public struct BalloonStation: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    /// UTC hours at which it reports
    public var hours: [Int]

    public static let all: [BalloonStation] = [
        BalloonStation(id: "26629", name: "Kaunas", coordinate: Coordinate(lat: 54.88, lon: 23.84), hours: [12]),
        BalloonStation(id: "12374", name: "Varšuva", coordinate: Coordinate(lat: 52.40, lon: 20.97), hours: [0, 12]),
        BalloonStation(id: "26038", name: "Talinas", coordinate: Coordinate(lat: 59.40, lon: 24.60), hours: [0]),
    ]

    /// The nearest stations within 600 km, at most two
    public static func near(_ home: Coordinate) -> [BalloonStation] {
        let close = all.filter { Geo.distanceKm(home, $0.coordinate) <= 600 }
        return Array(close.sorted { Geo.distanceKm(home, $0.coordinate) < Geo.distanceKm(home, $1.coordinate) }.prefix(2))
    }
}

/// The layer of a balloon ascent that bends radio waves most
public struct Sounding: Codable, Hashable, Sendable, Identifiable {
    public enum Bending: Sendable { case normal, weak, strong, duct }

    public var station: String
    public var time: Date
    /// How fast refractivity falls with height, units per km. About 39 in normal air.
    public var gradient: Double
    /// Metres above the station
    public var bottom: Double
    public var top: Double
    public var id: String { "\(station) \(time.timeIntervalSince1970)" }

    public init(station: String, time: Date, gradient: Double, bottom: Double, top: Double) {
        self.station = station
        self.time = time
        self.gradient = gradient
        self.bottom = bottom
        self.top = top
    }

    /// 79 is where super-refraction starts and 157 where a wave follows the ground; 55 is our own limit
    public var bending: Bending {
        gradient >= 157 ? .duct : gradient >= 79 ? .strong : gradient >= 55 ? .weak : .normal
    }

    /// Layers above this height are not looked at
    public static let ceiling = 2000.0
    /// Thinner layers than this are mostly noise of the instrument
    static let thinnest = 50.0
    static let thickest = 300.0

    /// Radio refractivity from pressure in hPa, temperature and dew point in degrees Celsius
    static func refractivity(pressure p: Double, temperature t: Double, dewPoint d: Double) -> Double {
        let vapour = 6.1121 * exp((18.678 - d / 234.5) * d / (257.14 + d))
        let k = t + 273.15
        return 77.6 * p / k + 3.732e5 * vapour / (k * k)
    }

    /// Height above the station and refractivity of each complete line of the page
    static func levels(page: String) -> [(height: Double, n: Double)] {
        let text = page.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        var out: [(height: Double, n: Double)] = []
        var ground: Double?
        for line in text.components(separatedBy: .newlines) {
            let c = Array(line)
            guard c.count >= 28 else { continue }
            // four columns of seven characters; an empty one means a missing value
            var v: [Double] = []
            for column in 0 ..< 4 {
                let field = String(c[column * 7 ..< column * 7 + 7]).trimmingCharacters(in: .whitespaces)
                if let number = Double(field) { v.append(number) }
            }
            guard v.count == 4, v[0] > 0, v[0] < 1100, v[2] > -100, v[2] < 60, v[3] > -150, v[3] < 60 else { continue }
            let base = ground ?? v[1]
            ground = base
            let n = refractivity(pressure: v[0], temperature: v[2], dewPoint: v[3])
            if v[1] - base <= ceiling { out.append((height: v[1] - base, n: n)) }
        }
        return out
    }

    /// nil when the page holds too few levels
    public init?(page: String, station: String, time: Date) {
        let all = Self.levels(page: page)
        guard all.count >= 4 else { return nil }
        var best: (gradient: Double, bottom: Double, top: Double)?
        for i in 0 ..< all.count - 1 {
            for j in i + 1 ..< all.count {
                let depth = all[j].height - all[i].height
                // neighbours further apart than the thickest layer still have to be looked at
                guard depth >= Self.thinnest, depth <= Self.thickest || j == i + 1 else { continue }
                let g = (all[i].n - all[j].n) / depth * 1000
                if g > best?.gradient ?? -Double.infinity { best = (g, all[i].height, all[j].height) }
            }
        }
        guard let b = best else { return nil }
        self.init(station: station, time: time, gradient: b.gradient, bottom: b.bottom, top: b.top)
    }
}

/// Balloon measurements of the University of Wyoming, https://weather.uwyo.edu/upperair/
public struct SoundingClient: Sendable {
    public static let pageURL = URL(string: "https://weather.uwyo.edu/upperair/sounding.shtml")!

    let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    static func url(station: String, time: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd'%20'HH:mm:ss"
        return URL(string: "https://weather.uwyo.edu/wsgi/sounding?datetime=\(f.string(from: time))&id=\(station)&type=TEXT:LIST&src=FM35")!
    }

    /// Ascents of today and the three days before, newest first
    static func times(_ s: BalloonStation, now: Date) -> [Date] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = utc.startOfDay(for: now)
        var out: [Date] = []
        for back in 0 ... 3 {
            for hour in s.hours {
                let t = day.addingTimeInterval(TimeInterval((hour - back * 24) * 3600))
                if t <= now { out.append(t) }
            }
        }
        return out.sorted(by: >)
    }

    /// Everything measured near home, newest first. An ascent that is not published is left out;
    /// `failed` counts requests without any usable answer.
    public func recent(near home: Coordinate, now: Date = Date()) async -> (found: [Sounding], failed: Int) {
        let http = self.http
        var found: [Sounding] = []
        var failed = 0
        for station in BalloonStation.near(home) {
            await withTaskGroup(of: (Sounding?, Bool).self) { group in
                for time in Self.times(station, now: now) {
                    group.addTask {
                        guard let r = try? await http.get(Self.url(station: station.id, time: time), range: nil) else { return (nil, true) }
                        // the server says 404 where there was no ascent
                        guard r.status == 200 else { return (nil, r.status != 404) }
                        let s = Sounding(page: String(decoding: r.body, as: UTF8.self), station: station.name, time: time)
                        return (s, s == nil)
                    }
                }
                for await (s, bad) in group {
                    if let s = s { found.append(s) }
                    if bad { failed += 1 }
                }
            }
        }
        found.sort { a, b in a.time != b.time ? a.time > b.time : a.station < b.station }
        return (found, failed)
    }
}
