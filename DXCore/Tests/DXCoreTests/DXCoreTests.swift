import XCTest
@testable import DXCore

/// A small uncompressed float GeoTIFF: 8 byte header, rows, directory, tables
func makeTiff(width: Int, height: Int, originLon: Double, originLat: Double, scale: Double,
              value: (Int, Int) -> Float) -> Data {
    var d = Data()
    func u16(_ v: Int) { d.append(UInt8(v & 255)); d.append(UInt8((v >> 8) & 255)) }
    func u32(_ v: Int) { for i in 0 ..< 4 { d.append(UInt8((v >> (8 * i)) & 255)) } }
    func f64(_ v: Double) { let b = v.bitPattern; for i in 0 ..< 8 { d.append(UInt8((b >> UInt64(8 * i)) & 255)) } }
    let rowBytes = width * 4
    let ifd = 8 + rowBytes * height
    d.append(contentsOf: [0x49, 0x49, 42, 0])
    u32(ifd)
    for r in 0 ..< height {
        for c in 0 ..< width {
            let b = value(r, c).bitPattern
            for i in 0 ..< 4 { d.append(UInt8((b >> UInt32(8 * i)) & 255)) }
        }
    }
    let entries = 10
    let tables = ifd + 2 + entries * 12 + 4
    let offsetsAt = tables
    let scaleAt = offsetsAt + height * 4
    let tieAt = scaleAt + 24
    func short(_ tag: Int, _ v: Int) { u16(tag); u16(3); u32(1); u16(v); u16(0) }
    u16(entries)
    short(256, width)
    short(257, height)
    short(258, 32)
    short(259, 1)
    u16(273); u16(4); u32(height); u32(offsetsAt)
    short(277, 1)
    short(278, 1)
    short(339, 3)
    u16(33550); u16(12); u32(3); u32(scaleAt)
    u16(33922); u16(12); u32(6); u32(tieAt)
    u32(0)
    for r in 0 ..< height { u32(8 + r * rowBytes) }
    f64(scale); f64(scale); f64(0)
    f64(0); f64(0); f64(0); f64(originLon); f64(originLat); f64(0)
    return d
}

/// Serves one file the way the real server does, with byte ranges
final class FakeServer: HTTPClient, @unchecked Sendable {
    let page: String
    let file: Data
    let honoursRanges: Bool
    /// Last-Modified by file name
    var modified: [String: String] = [:]

    init(page: String, file: Data, honoursRanges: Bool = true) {
        self.page = page
        self.file = file
        self.honoursRanges = honoursRanges
    }

    func get(_ url: URL, range: Range<Int>?) async throws -> HTTPResult {
        if url == F5LENClient.pageURL {
            return HTTPResult(status: 200, headers: [:], body: Data(page.utf8))
        }
        if let r = range, honoursRanges {
            var headers = ["content-range": "bytes \(r.lowerBound)-\(r.upperBound - 1)/\(file.count)"]
            if let m = modified[url.lastPathComponent] { headers["last-modified"] = m }
            return HTTPResult(status: 206, headers: headers, body: file.subdata(in: r))
        }
        return HTTPResult(status: 200, headers: [:], body: file)
    }
}

final class DXCoreTests: XCTestCase {
    let home = Coordinate(lat: 54.749, lon: 23.49)

    func testDistanceAndBearing() {
        let vilnius = Coordinate(lat: 54.687, lon: 25.28)
        let kaunas = Coordinate(lat: 54.898, lon: 23.904)
        XCTAssertEqual(Geo.distanceKm(vilnius, kaunas), 91.5, accuracy: 3)
        let p = Geo.destination(from: home, bearing: 300, distanceKm: 500)
        XCTAssertEqual(Geo.distanceKm(home, p), 500, accuracy: 0.5)
        XCTAssertEqual(Geo.bearing(from: home, to: p), 300, accuracy: 0.5)
    }

    func testSectors() {
        XCTAssertEqual(Geo.sector(ofBearing: 0), 0)
        XCTAssertEqual(Geo.sector(ofBearing: 350), 0)
        XCTAssertEqual(Geo.sector(ofBearing: 44), 1)
        XCTAssertEqual(Geo.sector(ofBearing: 270), 6)
        XCTAssertEqual(Geo.sector(ofBearing: 315), 7)
        XCTAssertEqual(Geo.sector(ofBearing: 337.4), 7)
        XCTAssertEqual(Geo.sector(ofBearing: 337.6), 0)
    }

    func testLevels() {
        XCTAssertEqual(TropoLevel(value: 44.9), .none)
        XCTAssertEqual(TropoLevel(value: 45), .weak)
        XCTAssertEqual(TropoLevel(value: 59.9), .moderate)
        XCTAssertEqual(TropoLevel(value: 60), .good)
        XCTAssertEqual(TropoLevel(value: 109), .strong)
        XCTAssertEqual(TropoLevel(value: 110), .veryStrong)
        XCTAssertEqual(TropoLevel(value: 200), .duct)
        XCTAssertTrue(TropoLevel.good > TropoLevel.weak)
    }

    func testTiffLayoutFromTailAndFromWholeFile() throws {
        let file = makeTiff(width: 5, height: 4, originLon: -180.125, originLat: 70.125, scale: 0.25) { r, c in Float(r * 10 + c) }
        let h = try Tiff.header(file.prefix(16))
        XCTAssertTrue(h.littleEndian)
        XCTAssertEqual(h.ifdOffset, 88)
        let whole = try Tiff.layout(data: file, dataOffset: 0, ifdOffset: h.ifdOffset, littleEndian: true)
        let tail = try Tiff.layout(data: file.subdata(in: 88 ..< file.count), dataOffset: 88, ifdOffset: 88, littleEndian: true)
        XCTAssertEqual(whole, tail)
        XCTAssertEqual(whole.width, 5)
        XCTAssertEqual(whole.height, 4)
        XCTAssertEqual(whole.stripOffsets, [8, 28, 48, 68])
        XCTAssertEqual(whole.originLat, 70.125, accuracy: 1e-9)
        XCTAssertEqual(whole.originLon, -180.125, accuracy: 1e-9)
        XCTAssertEqual(whole.byteRange(rows: 1 ... 2), 28 ..< 68)
        XCTAssertEqual(whole.row(forLat: 70), 0)
        XCTAssertEqual(whole.row(forLat: 69.75), 1)
        XCTAssertEqual(whole.row(forLat: -80), 3)
        let w = try GridWindow(layout: whole, rows: 1 ... 2, raw: file.subdata(in: 28 ..< 68))
        XCTAssertEqual(w.value(row: 1, column: 0), 10)
        XCTAssertEqual(w.value(row: 2, column: 4), 24)
        XCTAssertNil(w.value(row: 0, column: 0))
        XCTAssertNil(w.value(row: 3, column: 0))
        XCTAssertEqual(w.value(at: Coordinate(lat: 69.75, lon: -179.75)), 11)
        XCTAssertEqual(w.lat(ofRow: 1), 69.75, accuracy: 1e-9)
    }

    func testTiffRejectsRubbish() {
        XCTAssertThrowsError(try Tiff.header(Data([1, 2, 3, 4, 5, 6, 7, 8])))
        XCTAssertThrowsError(try Tiff.header(Data([0x49, 0x49])))
        XCTAssertThrowsError(try Tiff.layout(data: Data([0x49, 0x49, 42, 0]), dataOffset: 0, ifdOffset: 100, littleEndian: true))
    }

    func testParseSteps() {
        let html = """
        <select id="prev" onchange="choixlayer(this.value, 1)">
        <option value="null">— Forecasts —</option>
        <option value="ww30-00.tif">30-12-2026 at 00h UTC</option>
        <option value="ww29-21.tif">29-12-2026 at 21h UTC</option>
        <option value="ww01-03.tif">01-01-2027 at 03h UTC</option>
        </select>
        <select id="archives" onchange="choixlayer(this.value, 2)">
        <option value="ww28-21.tif">28-12-2026 at 21h UTC</option>
        </select>
        """
        let steps = F5LENClient.parseSteps(html: html)
        XCTAssertEqual(steps.map { $0.file }, ["ww29-21.tif", "ww30-00.tif", "ww01-03.tif"])
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = utc.dateComponents([.year, .month, .day, .hour], from: steps[2].time)
        XCTAssertEqual(c.year, 2027)
        XCTAssertEqual(c.month, 1)
        XCTAssertEqual(c.day, 1)
        XCTAssertEqual(c.hour, 3)
        XCTAssertTrue(F5LENClient.parseSteps(html: "<html></html>").isEmpty)
    }

    /// The world grid of the real files, with the value chosen per cell
    func world(_ value: @escaping (Double, Double) -> Float) -> Data {
        makeTiff(width: 1441, height: 561, originLon: -180.125, originLat: 70.125, scale: 0.25) { r, c in
            value(70.0 - 0.25 * Double(r), -180.0 + 0.25 * Double(c))
        }
    }

    func testClientReadsWindowWithRangesAndWithout() async throws {
        let file = world { lat, lon in Float(lat) + Float(lon) / 1000 }
        let page = "<select id=\"prev\"><option value=\"ww29-12.tif\">29-12-2026 at 12h UTC</option></select>"
        for ranges in [true, false] {
            let client = F5LENClient(http: FakeServer(page: page, file: file, honoursRanges: ranges))
            let steps = try await client.steps(now: Date(timeIntervalSince1970: 0))
            XCTAssertEqual(steps.count, 1)
            let info = try await client.layout(file: steps[0].file)
            XCTAssertEqual(info.total, file.count)
            XCTAssertEqual(info.layout.width, 1441)
            let w = try await client.window(for: steps[0], around: home, layout: info.layout, total: info.total)
            let v = try XCTUnwrap(w.value(at: home))
            XCTAssertEqual(v, 54.75 + 23.5 / 1000, accuracy: 0.01)
            XCTAssertNotNil(w.value(at: Coordinate(lat: 66, lon: 10)))
            XCTAssertNil(w.value(at: Coordinate(lat: 30, lon: 10)))
        }
    }

    func testAnalysisOfUniformField() async throws {
        let file = world { _, _ in 65 }
        let client = F5LENClient(http: FakeServer(page: "", file: file))
        let info = try await client.layout(file: "ww29-12.tif")
        let step = ForecastStep(file: "ww29-12.tif", time: Date(timeIntervalSince1970: 1_800_000_000))
        let w = try await client.window(for: step, around: home, layout: info.layout, total: info.total)
        let a = Analyzer.analyze(step: step, window: w, home: home, places: Places.all)
        XCTAssertEqual(a.home, 65)
        XCTAssertEqual(a.directions.count, 8)
        for d in a.directions {
            XCTAssertEqual(d.level, .good)
            XCTAssertEqual(d.reachKm, 1200)
        }
        XCTAssertFalse(a.places.isEmpty)
        XCTAssertTrue(a.places.allSatisfy { $0.level == .good })
        XCTAssertFalse(a.places.contains { $0.name == "Kaunas" })
        XCTAssertEqual(a.peak?.value, 65)
        XCTAssertEqual(a.score, 3 * 10_000 + 1200)
    }

    func testAnalysisFindsTheGoodSide() async throws {
        // strong over the sea to the west, nothing to the east
        let file = world { _, lon in lon < 23.0 ? 80 : 30 }
        let client = F5LENClient(http: FakeServer(page: "", file: file))
        let info = try await client.layout(file: "x.tif")
        let step = ForecastStep(file: "x.tif", time: Date(timeIntervalSince1970: 1_800_000_000))
        let w = try await client.window(for: step, around: home, layout: info.layout, total: info.total)
        let a = Analyzer.analyze(step: step, window: w, home: home, places: Places.all)
        XCTAssertEqual(a.home, 30)
        XCTAssertEqual(a.directions[6].level, .strong)
        XCTAssertGreaterThanOrEqual(a.directions[6].reachKm, 600)
        XCTAssertEqual(a.directions[2].level, .none)
        XCTAssertEqual(a.directions[2].reachKm, 0)
        XCTAssertEqual(a.best?.level, .strong)
        XCTAssertTrue([5, 6, 7].contains(a.best?.sector ?? -1))
        let gdansk = try XCTUnwrap(a.places.first { $0.name == "Gdanskas" })
        let minsk = try XCTUnwrap(a.places.first { $0.name == "Minskas" })
        XCTAssertEqual(gdansk.level, .strong)
        XCTAssertEqual(minsk.level, .none)
        XCTAssertEqual(a.peak?.value, 80)
        XCTAssertTrue(Wording.headline(a).contains("lygis stiprus"))
    }

    func testLithuanianSites() async throws {
        let all = LithuanianSites.all
        XCTAssertEqual(all.count, 47)
        XCTAssertEqual(Set(all.map { $0.place.name }).count, all.count)
        for s in all {
            XCTAssertTrue((53.88 ... 56.46).contains(s.place.coordinate.lat), s.place.name)
            XCTAssertTrue((20.9 ... 26.85).contains(s.place.coordinate.lon), s.place.name)
        }
        // good only to the east of 24 degrees
        let file = world { _, lon in lon > 24.0 ? 62 : 30 }
        let client = F5LENClient(http: FakeServer(page: "", file: file))
        let info = try await client.layout(file: "x.tif")
        let step = ForecastStep(file: "x.tif", time: Date(timeIntervalSince1970: 1_800_000_000))
        let w = try await client.window(for: step, around: home, layout: info.layout, total: info.total)
        let a = Analyzer.analyze(step: step, window: w, home: home, places: Places.all)
        let sites = try XCTUnwrap(a.sites)
        XCTAssertEqual(sites.count, all.count)
        let vilnius = try XCTUnwrap(sites.first { $0.name == "Vilnius" })
        XCTAssertEqual(vilnius.distanceKm, 111, accuracy: 2)
        XCTAssertEqual(vilnius.sector, 2)
        XCTAssertEqual(sites.first { $0.name == "Kaunas, Juragiai" }?.level, TropoLevel.none)
        XCTAssertEqual(sites.first { $0.name == "Klaipėda" }?.level, TropoLevel.none)
        XCTAssertEqual(sites.first { $0.name == "Visaginas" }?.level, .good)
        for (x, y) in zip(sites, sites.dropFirst()) {
            XCTAssertTrue(x.level > y.level || (x.level == y.level && x.distanceKm <= y.distanceKm))
        }
        XCTAssertTrue(Wording.sites(sites).contains("iš 47"), Wording.sites(sites))
        // a result saved by an older version has no sites and still opens
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        old["sites"] = nil
        let read = try JSONDecoder().decode(StepAnalysis.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(read.sites)
        XCTAssertEqual(read.places.count, a.places.count)
    }

    func testNearDirection() async throws {
        // good only close to home
        let file = world { lat, lon in abs(lat - 54.75) < 0.7 && abs(lon - 23.5) < 1.4 ? 57 : 30 }
        let client = F5LENClient(http: FakeServer(page: "", file: file))
        let info = try await client.layout(file: "x.tif")
        let step = ForecastStep(file: "x.tif", time: Date(timeIntervalSince1970: 1_800_000_000))
        let w = try await client.window(for: step, around: home, layout: info.layout, total: info.total)
        let east = Analyzer.direction(w, home: home, sector: 2)
        XCTAssertEqual(east.level, .moderate)
        XCTAssertEqual(east.reachKm, 100)
    }

    func testLeftoverOfAnOlderRunIsRefused() async throws {
        let file = world { _, _ in 50 }
        let server = FakeServer(page: "", file: file)
        server.modified = ["new.tif": "Mon, 28 Dec 2026 18:49:03 GMT", "also.tif": "Mon, 28 Dec 2026 18:55:10 GMT",
                           "old.tif": "Mon, 14 Dec 2026 18:50:00 GMT"]
        let client = F5LENClient(http: server)
        let info = try await client.layout(file: "new.tif")
        let ref = try XCTUnwrap(info.modified)
        XCTAssertEqual(ref.timeIntervalSince1970, 1_798_483_743, accuracy: 1)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try await client.window(for: ForecastStep(file: "also.tif", time: t), around: home,
                                    layout: info.layout, total: info.total, reference: ref)
        do {
            _ = try await client.window(for: ForecastStep(file: "old.tif", time: t), around: home,
                                        layout: info.layout, total: info.total, reference: ref)
            XCTFail("the old file was accepted")
        } catch {
            XCTAssertEqual(error as? F5LENError, .stale)
        }
    }

    /// A map of the real size: background everywhere, one painted block, one white line through it
    func hepburn(index colour: (UInt8, UInt8, UInt8), lon: ClosedRange<Double>, lat: ClosedRange<Double>) throws -> HepburnMap {
        var px = [UInt8](repeating: 20, count: HepburnMap.width * HepburnMap.height * 4)
        let a = HepburnMap.pixel(for: Coordinate(lat: lat.upperBound, lon: lon.lowerBound))
        let b = HepburnMap.pixel(for: Coordinate(lat: lat.lowerBound, lon: lon.upperBound))
        for y in a.y ... b.y {
            for x in a.x ... b.x {
                let i = (y * HepburnMap.width + x) * 4
                let line = x == (a.x + b.x) / 2
                px[i] = line ? 255 : colour.0
                px[i + 1] = line ? 255 : colour.1
                px[i + 2] = line ? 255 : colour.2
            }
        }
        return try HepburnMap(width: HepburnMap.width, height: HepburnMap.height, rgba: Data(px))
    }

    func testHepburnPixelsAndIndex() throws {
        let p = HepburnMap.pixel(for: Coordinate(lat: 69, lon: 15))
        XCTAssertEqual(p.x, 73)
        XCTAssertEqual(p.y, 111)
        let q = HepburnMap.pixel(for: Coordinate(lat: 42, lon: 65))
        XCTAssertEqual(q.x, 843)
        XCTAssertEqual(q.y, 610)
        let m = try hepburn(index: (51, 119, 255), lon: 16 ... 22, lat: 52 ... 58)
        XCTAssertEqual(m.value(at: Coordinate(lat: 55, lon: 17)), 2)
        // on the white line the neighbour's colour counts
        XCTAssertEqual(m.value(at: Coordinate(lat: 55, lon: 19)), 2)
        XCTAssertEqual(m.value(at: home), 0)
        XCTAssertNil(m.value(at: Coordinate(lat: 55, lon: 5)))
        XCTAssertNil(m.value(at: Coordinate(lat: 30, lon: 20)))
        let odd = try hepburn(index: (255, 60, 0), lon: 16 ... 22, lat: 52 ... 58)
        XCTAssertEqual(odd.value(at: Coordinate(lat: 55, lon: 17)), 4)
        XCTAssertThrowsError(try HepburnMap(width: 10, height: 10, rgba: Data(count: 400)))
        XCTAssertEqual(HepburnMap.file(hour: 6), "eeu006.png")
        XCTAssertFalse(HepburnMap.isPNG(Data("<html>One moment".utf8)))
    }

    func testHepburnAnalysis() throws {
        let m = try hepburn(index: (2, 208, 161), lon: 14 ... 22.5, lat: 50 ... 60)
        let step = ForecastStep(file: "eeu006.png", time: Date(timeIntervalSince1970: 1_800_000_000))
        let a = Analyzer.analyze(step: step, window: m, home: home, places: Places.all, scale: HepburnMap.thresholds)
        XCTAssertEqual(a.home, 0)
        XCTAssertEqual(a.directions[6].level, .moderate)
        XCTAssertEqual(a.directions[2].level, .none)
        XCTAssertEqual(a.peak?.value, 3)
        XCTAssertTrue(Wording.home(a).contains("pagerėjimo nėra"))
    }

    func testHepburnTitleTime() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 3))!
        let d = try XCTUnwrap(HepburnMap.validTime(title: "Hepburn Tropo Index Valid 1800 UTC Mon Dec 28 Eastern Europe", now: now))
        let c = utc.dateComponents([.year, .month, .day, .hour], from: d)
        XCTAssertEqual(c.year, 2026)
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 28)
        XCTAssertEqual(c.hour, 18)
        XCTAssertNil(HepburnMap.validTime(title: "COPYRIGHT 2026 WILLIAM R HEPBURN", now: now))
    }

    /// Lines as the Wyoming page prints them: Kaunas, 1 January 2027, 12 UTC
    static let kaunas = """
    <PRE>   PRES   HGHT   TEMP   DWPT   RELH   MIXR
      990.0     77    5.0    2.2     82   4.53
      952.0    393    2.2    0.6     89   4.20
      941.0    486    2.4   -3.6     65   3.11
      925.0    623    1.4   -5.6     60   2.72
      919.0    675    1.0   -6.0     60   2.66
      900.0    845                   60   2.66
      856.0   1241   -4.0   -7.6     76   2.51
    </PRE>
    """

    func testSoundingFindsTheLayer() throws {
        let t = Date(timeIntervalSince1970: 1_798_804_800)
        let s = try XCTUnwrap(Sounding(page: Self.kaunas, station: "Kaunas", time: t))
        XCTAssertEqual(s.gradient, 126, accuracy: 1)
        XCTAssertEqual(s.bottom, 316)
        XCTAssertEqual(s.top, 409)
        XCTAssertEqual(s.bending, .strong)
        XCTAssertTrue(Wording.sounding(s).hasPrefix("Kaunas, "))
        XCTAssertTrue(Wording.sounding(s).contains("stiprus bangas lenkiantis sluoksnis nuo 320 iki 410 m"))
        XCTAssertNil(Sounding(page: "Unable to retrieve the data", station: "Kaunas", time: t))
    }

    func testBalloonStationsAndTimes() {
        let near = BalloonStation.near(Coordinate(lat: 54.9, lon: 23.9))
        XCTAssertEqual(near.map(\.name), ["Kaunas", "Varšuva"])
        XCTAssertTrue(BalloonStation.near(Coordinate(lat: 0, lon: 0)).isEmpty)
        // 2 January 2027, 12:48 UTC
        let now = Date(timeIntervalSince1970: 1_798_894_080)
        let times = SoundingClient.times(near[0], now: now)
        XCTAssertEqual(times.count, 4)
        XCTAssertEqual(SoundingClient.url(station: "26629", time: times[1]).absoluteString,
                       "https://weather.uwyo.edu/wsgi/sounding?datetime=2027-01-01%2012:00:00&id=26629&type=TEXT:LIST&src=FM35")
    }

    func testWording() {
        let zone = TimeZone(identifier: "Europe/Vilnius")!
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let d = utc.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 19))!
        let t = Wording.time(d, zone: zone)
        XCTAssertTrue(t.contains("21 val."), t)
        XCTAssertTrue(t.contains("29 d."), t)
        XCTAssertEqual(Wording.km(563), "560 km")
        XCTAssertEqual(Wording.km(23.4), "23 km")
        XCTAssertEqual(Wording.direction(DirectionResult(sector: 7, level: .good, reachKm: 700, typical: 62)),
                       "Šiaurės vakarai: lygis geras iki 700 km.")
        XCTAssertEqual(Wording.age(since: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 7800)), "prieš 2 val. 10 min.")
    }
}
