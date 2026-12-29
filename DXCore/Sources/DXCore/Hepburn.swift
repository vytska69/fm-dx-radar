import Foundation

public enum HepburnError: Error, LocalizedError, Equatable {
    case notImage
    case wrongSize(Int, Int)

    public var errorDescription: String? {
        switch self {
        case .notImage: return "Hepburn puslapis vietoj žemėlapio atsiuntė ne paveikslėlį. Greičiausiai tai botų patikra."
        case .wrongSize(let w, let h): return "Hepburn žemėlapio dydis \(w) x \(h) ne toks, kokio tikėjausi. Gal pasikeitė žemėlapio sandara."
        }
    }
}

/// One Eastern Europe map of the Hepburn Tropo Index, https://www.dxinfocentre.com/tropo_eeu.html,
/// as decoded pixels. The picture is a plain latitude and longitude grid, measured on a real map:
/// the 15E tick is at x 73 and the 65E tick at x 843; the 69N tick at y 111 and the 42N tick at y 610.
public struct HepburnMap: Field, Sendable {
    public static let pageURL = URL(string: "https://www.dxinfocentre.com/tropo_eeu.html")!
    public static let width = 932
    public static let height = 720
    /// Forecast hours that the site publishes
    public static let hours: [Int] = [6, 9, 12, 15, 18, 21, 24, 27, 30, 36, 39, 42, 48, 54, 60, 66, 72, 78, 84, 90, 96,
                                      102, 108, 114, 120, 126, 132, 138, 144]
    /// Index 1 to 2 weak, 3 moderate, 4 good, 5 to 6 strong, 7 to 8 very strong, 9 and more extreme.
    /// Hepburn's own guide calls 1 marginal, 3 moderate, 5 strong and 9 extreme; the words between are ours.
    public static let thresholds: [Float] = [1, 3, 4, 5, 7, 9]

    static let frameX = 43 ... 887
    static let frameY = 66 ... 654
    /// Colours seen on real maps, in the order of the index. Brighter ones are not known yet.
    static let known: [(r: Int, g: Int, b: Int, index: Float)] = [
        (20, 20, 20, 0), (130, 0, 220, 1), (51, 119, 255, 2), (2, 208, 161, 3),
    ]
    /// What an unknown bright colour counts as
    static let unknownIndex: Float = 4

    let rgba: Data

    public static func file(hour: Int) -> String {
        String(format: "eeu%03d.png", hour)
    }

    public static func url(hour: Int) -> URL {
        URL(string: "https://www.dxinfocentre.com/tr_map/fcst/" + file(hour: hour))!
    }

    public static func isPNG(_ data: Data) -> Bool {
        data.count > 8 && [UInt8](data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47]
    }

    /// `rgba` holds 4 bytes for every pixel, row after row from the top
    public init(width: Int, height: Int, rgba: Data) throws {
        guard width == Self.width, height == Self.height else { throw HepburnError.wrongSize(width, height) }
        guard rgba.count == width * height * 4 else { throw HepburnError.notImage }
        self.rgba = Data(rgba)
    }

    public static func pixel(for c: Coordinate) -> (x: Int, y: Int) {
        let x = 73.0 + (c.lon - 15.0) * 15.4
        let y = 111.0 + (69.0 - c.lat) * (499.0 / 27.0)
        return (Int(x.rounded()), Int(y.rounded()))
    }

    /// The index painted in one pixel; nil for a border line, a coast line or lettering
    func index(x: Int, y: Int) -> Float? {
        let i = (y * Self.width + x) * 4
        let (r, g, b): (Int, Int, Int) = rgba.withUnsafeBytes { p in
            (Int(p[i]), Int(p[i + 1]), Int(p[i + 2]))
        }
        for k in Self.known {
            let d = abs(r - k.r) + abs(g - k.g) + abs(b - k.b)
            if d <= 36 { return k.index }
        }
        let high = max(r, g, b)
        let low = min(r, g, b)
        // white lines and black gaps carry no colour
        if high - low < 60 { return nil }
        return Self.unknownIndex
    }

    public func value(at c: Coordinate) -> Float? {
        let p = Self.pixel(for: c)
        guard Self.frameX.contains(p.x), Self.frameY.contains(p.y) else { return nil }
        if let v = index(x: p.x, y: p.y) { return v }
        // on a line: take the nearest painted pixel
        for radius in 1 ... 5 {
            var found: Float?
            for dy in -radius ... radius {
                for dx in -radius ... radius where max(abs(dx), abs(dy)) == radius {
                    let x = p.x + dx
                    let y = p.y + dy
                    guard Self.frameX.contains(x), Self.frameY.contains(y), let v = index(x: x, y: y) else { continue }
                    found = max(found ?? v, v)
                }
            }
            if let v = found { return v }
        }
        return nil
    }

    /// The time in the map's title, "Hepburn Tropo Index Valid 1800 UTC Mon Dec 28 Eastern Europe".
    /// The title has no year, so the year that puts the date nearest to `now` is taken.
    public static func validTime(title: String, now: Date = Date()) -> Date? {
        let pattern = "Valid\\s*([0-9]{2})([0-9]{2})\\s*UTC\\s*[A-Za-z]{3}\\s*([A-Za-z]{3})\\s*([0-9]{1,2})"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = title as NSString
        guard let m = re.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let hour = Int(ns.substring(with: m.range(at: 1))),
              let minute = Int(ns.substring(with: m.range(at: 2))),
              let mi = months.firstIndex(of: ns.substring(with: m.range(at: 3)).lowercased()),
              let day = Int(ns.substring(with: m.range(at: 4))),
              hour < 24, minute < 60, day >= 1, day <= 31
        else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let year = utc.component(.year, from: now)
        var best: Date?
        for y in [year - 1, year, year + 1] {
            guard let d = utc.date(from: DateComponents(year: y, month: mi + 1, day: day, hour: hour, minute: minute)) else { continue }
            if best == nil || abs(d.timeIntervalSince(now)) < abs(best!.timeIntervalSince(now)) { best = d }
        }
        return best
    }
}
