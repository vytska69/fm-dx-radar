import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResult: Sendable {
    public var status: Int
    /// Names in lower case
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String], body: Data) {
        self.status = status
        self.headers = headers
        self.body = body
    }
}

public protocol HTTPClient: Sendable {
    func get(_ url: URL, range: Range<Int>?) async throws -> HTTPResult
}

public struct URLSessionHTTPClient: HTTPClient {
    public init() {}

    public func get(_ url: URL, range: Range<Int>?) async throws -> HTTPResult {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 90)
        if let r = range {
            request.setValue("bytes=\(r.lowerBound)-\(r.upperBound - 1)", forHTTPHeaderField: "Range")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw F5LENError.badResponse("atsakymas ne HTTP") }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        return HTTPResult(status: http.statusCode, headers: headers, body: data)
    }
}

public enum F5LENError: Error, LocalizedError, Equatable {
    case http(Int)
    case badResponse(String)
    case noSteps
    case layoutChanged
    /// The file is a leftover of an older run
    case stale

    public var errorDescription: String? {
        switch self {
        case .http(let code): return "F5LEN svetainė atsakė klaidos kodu \(code)."
        case .badResponse(let why): return "Nesuprantamas F5LEN atsakymas: \(why)."
        case .noSteps: return "F5LEN puslapyje neradau prognozių sąrašo. Gal pasikeitė puslapio sandara."
        case .layoutChanged: return "Pasikeitė F5LEN failo sandara."
        case .stale: return "F5LEN failas yra senos prognozės likutis."
        }
    }
}

public struct ForecastStep: Codable, Hashable, Sendable, Identifiable {
    public var file: String
    public var time: Date
    public var id: String { file }

    public init(file: String, time: Date) {
        self.file = file
        self.time = time
    }
}

/// The worldwide refractive index forecast of F5LEN, https://tropo.f5len.org/WW/
public struct F5LENClient: Sendable {
    public static let pageURL = URL(string: "https://tropo.f5len.org/WW/")!
    public static let imagesURL = URL(string: "https://tropo.f5len.org/WW/images/")!
    /// Degrees of latitude fetched to each side of home, about 1550 km
    public static let latitudeSpan = 14.0

    let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// The forecast list of the page: `<option value="ww29-12.tif">29-12-2026 at 12h UTC</option>`
    public static func parseSteps(html: String) -> [ForecastStep] {
        var text = html
        if let a = html.range(of: "id=\"prev\""),
           let b = html.range(of: "</select>", range: a.upperBound ..< html.endIndex) {
            text = String(html[a.upperBound ..< b.lowerBound])
        }
        let pattern = "value=\"(ww[0-9]{2}-[0-9]{2}\\.tif)\"[^>]*>\\s*([0-9]{2})-([0-9]{2})-([0-9]{4}) at ([0-9]{2})h UTC"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let ns = text as NSString
        var seen = Set<String>()
        var out: [ForecastStep] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let file = ns.substring(with: m.range(at: 1))
            guard let day = Int(ns.substring(with: m.range(at: 2))),
                  let month = Int(ns.substring(with: m.range(at: 3))),
                  let year = Int(ns.substring(with: m.range(at: 4))),
                  let hour = Int(ns.substring(with: m.range(at: 5))),
                  let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)),
                  seen.insert(file).inserted
            else { continue }
            out.append(ForecastStep(file: file, time: date))
        }
        return out.sorted { $0.time < $1.time }
    }

    /// Steps that are not older than three hours
    public func steps(now: Date = Date()) async throws -> [ForecastStep] {
        let r = try await http.get(Self.pageURL, range: nil)
        guard r.status == 200 else { throw F5LENError.http(r.status) }
        let all = Self.parseSteps(html: String(decoding: r.body, as: UTF8.self))
        let fresh = all.filter { $0.time >= now.addingTimeInterval(-3 * 3600) }
        guard !fresh.isEmpty else { throw F5LENError.noSteps }
        return fresh
    }

    /// The whole length from `Content-Range: bytes 0-15/3237354`
    static func totalLength(_ r: HTTPResult) -> Int? {
        guard let value = r.headers["content-range"], let slash = value.lastIndex(of: "/") else { return nil }
        return Int(value[value.index(after: slash)...].trimmingCharacters(in: .whitespaces))
    }

    /// `Last-Modified: Mon, 28 Dec 2026 18:49:03 GMT`
    static func modified(_ r: HTTPResult) -> Date? {
        guard let value = r.headers["last-modified"] else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: value)
    }

    /// The server keeps files of older runs under names the page still lists.
    /// A file belongs to the current run when it was written within a few hours of the first one.
    static func isStale(_ r: HTTPResult, reference: Date?) -> Bool {
        guard let m = modified(r), let ref = reference else { return false }
        return abs(m.timeIntervalSince(ref)) > 6 * 3600
    }

    static func url(_ file: String) -> URL {
        imagesURL.appendingPathComponent(file)
    }

    /// Reads the directory of one file with two small requests, or the whole file where the server ignores ranges
    public func layout(file: String) async throws -> (layout: TiffLayout, total: Int, modified: Date?) {
        let url = Self.url(file)
        let head = try await http.get(url, range: 0 ..< 16)
        if head.status == 206, let total = Self.totalLength(head) {
            let h = try Tiff.header(head.body)
            if h.ifdOffset > 0, h.ifdOffset < total {
                let tail = try await http.get(url, range: h.ifdOffset ..< total)
                if tail.status == 206,
                   let found = try? Tiff.layout(data: tail.body, dataOffset: h.ifdOffset, ifdOffset: h.ifdOffset,
                                                littleEndian: h.littleEndian) {
                    return (found, total, Self.modified(head))
                }
            }
        }
        var whole = head
        if head.status != 200 {
            whole = try await http.get(url, range: nil)
        }
        guard whole.status == 200 else { throw F5LENError.http(whole.status) }
        let h = try Tiff.header(whole.body)
        let found = try Tiff.layout(data: whole.body, dataOffset: 0, ifdOffset: h.ifdOffset, littleEndian: h.littleEndian)
        return (found, whole.body.count, Self.modified(whole))
    }

    /// Whole rows between two latitudes
    public func window(file: String, layout: TiffLayout, total: Int, latMax: Double, latMin: Double,
                       reference: Date? = nil) async throws -> GridWindow {
        let first = layout.row(forLat: max(latMax, latMin))
        let last = max(first, layout.row(forLat: min(latMax, latMin)))
        let rows = first ... last
        guard let range = layout.byteRange(rows: rows) else { throw F5LENError.badResponse("eilutės faile ne iš eilės") }
        let r = try await http.get(Self.url(file), range: range)
        if Self.isStale(r, reference: reference) { throw F5LENError.stale }
        switch r.status {
        case 206:
            guard Self.totalLength(r) == total, r.body.count == range.count else { throw F5LENError.layoutChanged }
            return try GridWindow(layout: layout, rows: rows, raw: r.body)
        case 200:
            guard r.body.count == total, range.upperBound <= r.body.count else { throw F5LENError.layoutChanged }
            let start = r.body.startIndex
            return try GridWindow(layout: layout, rows: rows,
                                  raw: r.body.subdata(in: (start + range.lowerBound) ..< (start + range.upperBound)))
        default:
            throw F5LENError.http(r.status)
        }
    }

    /// The rows around home; reads the directory again when this file is not laid out like the first one
    public func window(for step: ForecastStep, around home: Coordinate, layout: TiffLayout, total: Int,
                       reference: Date? = nil) async throws -> GridWindow {
        let top = min(89.9, home.lat + Self.latitudeSpan)
        let bottom = max(-89.9, home.lat - Self.latitudeSpan)
        do {
            return try await window(file: step.file, layout: layout, total: total, latMax: top, latMin: bottom,
                                    reference: reference)
        } catch F5LENError.layoutChanged {
            let fresh = try await self.layout(file: step.file)
            return try await window(file: step.file, layout: fresh.layout, total: fresh.total, latMax: top, latMin: bottom,
                                    reference: reference)
        }
    }
}
