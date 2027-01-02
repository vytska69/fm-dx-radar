import Foundation

/// The grid of the MEPS weather model: a Lambert cone that touches the earth at 63.3 N, 15 E, cells of 2.5 km
public enum MepsGrid {
    public static let width = 949
    public static let height = 1069
    static let cell = 2500.0
    static let originX = -1_060_084.0
    static let originY = -1_332_517.9

    /// Column from the west and row from the south
    public static func position(of c: Coordinate) -> (x: Double, y: Double) {
        let radius = 6_371_000.0
        let phi = Geo.rad(63.3)
        let n = sin(phi)
        let f = cos(phi) * pow(tan(Double.pi / 4 + phi / 2), n) / n
        let rho0 = radius * f / pow(tan(Double.pi / 4 + phi / 2), n)
        let rho = radius * f / pow(tan(Double.pi / 4 + Geo.rad(c.lat) / 2), n)
        let theta = n * Geo.rad(c.lon - 15)
        let x = rho * sin(theta)
        let y = rho0 - rho * cos(theta)
        return ((x - originX) / cell, (y - originY) / cell)
    }

    public static func covers(_ c: Coordinate) -> Bool {
        let p = position(of: c)
        return p.x >= 0 && p.x <= Double(width - 1) && p.y >= 0 && p.y <= Double(height - 1)
    }
}

/// Every few cells of the grid around home
public struct MepsWindow: Hashable, Sendable {
    public static let step = 8
    /// 460 km to each side; a multiple of the step, so that home is one of the cells
    static let half = 184
    var x0: Int
    var y0: Int
    var columns: Int
    var rows: Int

    init(x0: Int, y0: Int, columns: Int, rows: Int) {
        self.x0 = x0
        self.y0 = y0
        self.columns = columns
        self.rows = rows
    }

    public init?(around home: Coordinate) {
        guard MepsGrid.covers(home) else { return nil }
        let p = MepsGrid.position(of: home)
        let x = Int(p.x.rounded())
        let y = Int(p.y.rounded())
        let west = max(0, x - Self.half)
        let south = max(0, y - Self.half)
        let east = min(MepsGrid.width - 1, x + Self.half)
        let north = min(MepsGrid.height - 1, y + Self.half)
        self.init(x0: west, y0: south, columns: (east - west) / Self.step + 1, rows: (north - south) / Self.step + 1)
    }

    var x1: Int { x0 + (columns - 1) * Self.step }
    var y1: Int { y0 + (rows - 1) * Self.step }
}

public enum MepsError: Error, LocalizedError, Equatable {
    case http(Int)
    case noRun
    case badData

    public var errorDescription: String? {
        switch self {
        case .http(let code): return "MET Norway serveris atsakė klaidos kodu \(code)."
        case .noRun: return "MET Norway serveryje neradau naujos prognozės."
        case .badData: return "Nesuprantami MET Norway duomenys. Gal pasikeitė jų sandara."
        }
    }
}

/// For each cell, how strongly the layer that bends radio waves most does it.
/// The number is the fall of refractivity per kilometre of height: about 40 in normal air,
/// 79 where super-refraction starts, 157 where a wave follows the ground.
public struct MepsField: Field, Sendable {
    /// 79 and 157 are the textbook limits, those between and below are ours
    public static let thresholds: [Float] = [55, 67, 79, 100, 130, 157]
    /// The same in all directions, though the square map reaches further in its corners
    public static let reachKm = 400
    /// Metres above the ground up to which layers are looked at
    static let ceiling = 2000.0
    static let thinnest = 50.0
    static let thickest = 300.0

    let window: MepsWindow
    let values: [Float]

    public func value(at c: Coordinate) -> Float? {
        let p = MepsGrid.position(of: c)
        let column = ((p.x - Double(window.x0)) / Double(MepsWindow.step)).rounded()
        let row = ((p.y - Double(window.y0)) / Double(MepsWindow.step)).rounded()
        guard column >= 0, row >= 0, column < Double(window.columns), row < Double(window.rows) else { return nil }
        return values[Int(row) * window.columns + Int(column)]
    }

    /// Reads an OPeNDAP answer: a text that lists the arrays, then each one as two counts and big endian numbers
    public init(data: Data, window: MepsWindow) throws {
        let bytes = [UInt8](data)
        let marker = Array("\nData:\n".utf8)
        var split: Int?
        var at = 0
        while at + marker.count <= min(bytes.count, 20_000) {
            if bytes[at] == marker[0], Array(bytes[at ..< at + marker.count]) == marker {
                split = at
                break
            }
            at += 1
        }
        guard let end = split else { throw MepsError.badData }
        let header = String(decoding: bytes[0 ..< end], as: UTF8.self)
        var offset = end + marker.count

        func word(_ i: Int) -> UInt64 {
            var v: UInt64 = 0
            for k in 0 ..< 4 { v = v << 8 | UInt64(bytes[i + k]) }
            return v
        }

        let pattern = "(Float32|Float64) (\\w+)((?:\\[[^\\]]*\\])+);"
        guard let list = try? NSRegularExpression(pattern: pattern),
              let size = try? NSRegularExpression(pattern: "= ([0-9]+)\\]") else { throw MepsError.badData }
        let ns = header as NSString
        var arrays: [String: [Double]] = [:]
        for m in list.matches(in: header, range: NSRange(location: 0, length: ns.length)) {
            let wide = ns.substring(with: m.range(at: 1)) == "Float64"
            let dims = ns.substring(with: m.range(at: 3)) as NSString
            var count = 1
            for d in size.matches(in: dims as String, range: NSRange(location: 0, length: dims.length)) {
                guard let n = Int(dims.substring(with: d.range(at: 1))), n > 0, n < 100_000 else { throw MepsError.badData }
                count *= n
                guard count < 2_000_000 else { throw MepsError.badData }
            }
            let need = 8 + count * (wide ? 8 : 4)
            guard offset + need <= bytes.count, word(offset) == UInt64(count) else { throw MepsError.badData }
            var out: [Double] = []
            out.reserveCapacity(count)
            var i = offset + 8
            for _ in 0 ..< count {
                if wide {
                    out.append(Double(bitPattern: word(i) << 32 | word(i + 4)))
                    i += 8
                } else {
                    out.append(Double(Float(bitPattern: UInt32(word(i)))))
                    i += 4
                }
            }
            arrays[ns.substring(with: m.range(at: 2))] = out
            offset += need
        }

        let cells = window.columns * window.rows
        guard let ap = arrays["ap"], let b = arrays["b"], let t = arrays["air_temperature_ml"],
              let q = arrays["specific_humidity_ml"], let ps = arrays["surface_air_pressure"],
              ap.count >= 3, b.count == ap.count, ps.count == cells,
              t.count == cells * ap.count, q.count == t.count else { throw MepsError.badData }
        var found: [Float] = []
        found.reserveCapacity(cells)
        for cell in 0 ..< cells {
            guard let g = Self.steepest(cell: cell, cells: cells, ap: ap, b: b, temperature: t, humidity: q, ground: ps[cell])
            else { throw MepsError.badData }
            found.append(Float(g))
        }
        self.window = window
        self.values = found
    }

    /// The steepest fall of refractivity in one column of air; the last level is the one at the ground
    static func steepest(cell: Int, cells: Int, ap: [Double], b: [Double], temperature: [Double], humidity: [Double],
                         ground: Double) -> Double? {
        var heights: [Double] = []
        var index: [Double] = []
        var height = 0.0
        var below = ground
        var warmthBelow: Double?
        for level in stride(from: ap.count - 1, through: 0, by: -1) {
            let t = temperature[level * cells + cell]
            let q = max(0, humidity[level * cells + cell])
            let p = ap[level] + b[level] * ground
            guard t > 150, t < 350, q < 0.1, p > 0, p < below else { return nil }
            let warmth = t * (1 + 0.608 * q)
            let mean = (warmth + (warmthBelow ?? warmth)) / 2
            height += 29.271 * mean * log(below / p)
            below = p
            warmthBelow = warmth
            if height > ceiling { break }
            let hPa = p / 100
            let vapour = hPa * q / (0.622 + 0.378 * q)
            heights.append(height)
            index.append(77.6 * hPa / t + 373_200 * vapour / (t * t))
        }
        var best: Double?
        for i in heights.indices {
            for j in (i + 1) ..< max(i + 1, heights.count) {
                let depth = heights[j] - heights[i]
                if depth < thinnest { continue }
                if depth > thickest { break }
                let fall = (index[i] - index[j]) / depth * 1000
                if fall > (best ?? -Double.infinity) { best = fall }
            }
        }
        return best
    }
}

/// The MEPS forecast of the Nordic weather services, served by MET Norway.
/// It has thin layers near the ground, so it sees inversions that coarser forecasts smooth away.
public struct MepsClient: Sendable {
    public static let pageURL = URL(string: "https://thredds.met.no/thredds/catalog/mepslatest/catalog.html")!
    static let catalogURL = URL(string: "https://thredds.met.no/thredds/catalog/mepslatest/catalog.xml")!
    /// Forecast length of one run in hours
    static let length = 66
    static let every = 3

    public struct Step: Hashable, Sendable {
        public var file: String
        /// Hours since the start of the run
        public var hour: Int
        public var time: Date
    }

    let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// The runs listed in the catalogue, newest first
    static func runs(catalog: String) -> [(file: String, start: Date)] {
        guard let re = try? NSRegularExpression(pattern: "meps_det_2_5km_([0-9]{8}T[0-9]{2})Z\\.ncml") else { return [] }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd'T'HH"
        let ns = catalog as NSString
        var seen = Set<String>()
        var out: [(file: String, start: Date)] = []
        for m in re.matches(in: catalog, range: NSRange(location: 0, length: ns.length)) {
            let file = ns.substring(with: m.range)
            guard let start = f.date(from: ns.substring(with: m.range(at: 1))), seen.insert(file).inserted else { continue }
            out.append((file: file, start: start))
        }
        return out.sorted { a, b in a.start > b.start }
    }

    /// Each third hour that is not long past
    static func steps(file: String, start: Date, now: Date) -> [Step] {
        var out: [Step] = []
        for hour in stride(from: 0, through: length, by: every) {
            let time = start.addingTimeInterval(TimeInterval(hour * 3600))
            if time >= now.addingTimeInterval(-1.5 * 3600) { out.append(Step(file: file, hour: hour, time: time)) }
        }
        return out
    }

    /// The steps of each run from the last day, newest run first
    public func runs(now: Date = Date()) async throws -> [[Step]] {
        let r = try await http.get(Self.catalogURL, range: nil)
        guard r.status == 200 else { throw MepsError.http(r.status) }
        let fresh = Self.runs(catalog: String(decoding: r.body, as: UTF8.self)).filter { now.timeIntervalSince($0.start) < 24 * 3600 }
        guard !fresh.isEmpty else { throw MepsError.noRun }
        return fresh.map { Self.steps(file: $0.file, start: $0.start, now: now) }
    }

    static func url(_ s: Step, window w: MepsWindow) -> URL {
        let area = "[\(w.y0):\(MepsWindow.step):\(w.y1)][\(w.x0):\(MepsWindow.step):\(w.x1)]"
        // the lowest 31 of 65 levels reach about 2.4 km
        let query = "air_temperature_ml.air_temperature_ml[\(s.hour)][34:1:64]\(area),"
            + "specific_humidity_ml.specific_humidity_ml[\(s.hour)][34:1:64]\(area),"
            + "surface_air_pressure.surface_air_pressure[\(s.hour)][0]\(area),ap[34:1:64],b[34:1:64]"
        let safe = query.replacingOccurrences(of: "[", with: "%5B").replacingOccurrences(of: "]", with: "%5D")
        return URL(string: "https://thredds.met.no/thredds/dodsC/mepslatest/\(s.file).dods?\(safe)")!
    }

    public func field(_ s: Step, window: MepsWindow) async throws -> MepsField {
        let r = try await http.get(Self.url(s, window: window), range: nil)
        guard r.status == 200 else { throw MepsError.http(r.status) }
        return try MepsField(data: r.body, window: window)
    }
}
