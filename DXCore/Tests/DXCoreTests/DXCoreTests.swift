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

    func testMepsGrid() throws {
        let k = MepsGrid.position(of: Coordinate(lat: 54.88, lon: 23.84))
        XCTAssertEqual(k.x, 652, accuracy: 0.5)
        XCTAssertEqual(k.y, 173, accuracy: 0.5)
        XCTAssertNil(MepsWindow(around: Coordinate(lat: 40, lon: 23)))
        let w = try XCTUnwrap(MepsWindow(around: Coordinate(lat: 54.75, lon: 23.49)))
        XCTAssertEqual(w.y0, 0)
        XCTAssertLessThan(w.x1, MepsGrid.width)
        // home is itself one of the cells
        XCTAssertEqual((Int(MepsGrid.position(of: Coordinate(lat: 54.75, lon: 23.49)).x.rounded()) - w.x0) % MepsWindow.step, 0)
    }

    /// Nine real columns of air around Vilnius, 1 January 2027, 12 UTC. The expected numbers come from a separate calculation.
    func testMepsColumns() throws {
        let w = MepsWindow(x0: 679, y0: 162, columns: 3, rows: 3)
        let data = try XCTUnwrap(Data(base64Encoded: Self.mepsAnswer))
        let f = try MepsField(data: data, window: w)
        let expected: [Float] = [81.53, 116.35, 155.07, 101.30, 109.41, 89.59, 112.16, 136.71, 86.51]
        for (a, b) in zip(f.values, expected) { XCTAssertEqual(a, b, accuracy: 0.1) }
        XCTAssertEqual(try XCTUnwrap(f.value(at: Coordinate(lat: 54.69, lon: 25.15))), 109.41, accuracy: 0.1)
        XCTAssertNil(f.value(at: Coordinate(lat: 55.7, lon: 21.15)))
        XCTAssertThrowsError(try MepsField(data: data.prefix(2000), window: w))
        XCTAssertThrowsError(try MepsField(data: Data("Error {".utf8), window: w))
    }

    func testMepsRuns() {
        let list = MepsClient.runs(catalog: "a/meps_det_2_5km_20270102T06Z.ncml b/meps_det_2_5km_20270102T09Z.ncml meps_det_vc_2_5km_20270102T12Z.ncml")
        XCTAssertEqual(list.map(\.file), ["meps_det_2_5km_20270102T09Z.ncml", "meps_det_2_5km_20270102T06Z.ncml"])
        // 2 January 2027, 12:48 UTC
        let steps = MepsClient.steps(file: list[0].file, start: list[0].start, now: Date(timeIntervalSince1970: 1_798_894_080))
        XCTAssertEqual(steps.first?.hour, 3)
        XCTAssertEqual(steps.last?.hour, 66)
        let u = MepsClient.url(steps[0], window: MepsWindow(x0: 460, y0: 92, columns: 46, rows: 21)).absoluteString
        XCTAssertTrue(u.hasPrefix("https://thredds.met.no/thredds/dodsC/mepslatest/meps_det_2_5km_20270102T09Z.ncml.dods?air_temperature_ml.air_temperature_ml%5B3%5D%5B34:1:64%5D%5B92:8:252%5D%5B460:8:820%5D,"))
    }

    static let mepsAnswer = """
    RGF0YXNldCB7CiAgICBGbG9hdDY0IGFwW2h5YnJpZCA9IDMxXTsKICAgIEZsb2F0NjQgYltoeWJyaWQgPSAzMV07CiAgICBTdHJ1Y3R1cmUgewogICAg\
    ICAgIEZsb2F0MzIgc3BlY2lmaWNfaHVtaWRpdHlfbWxbdGltZSA9IDFdW2h5YnJpZCA9IDMxXVt5ID0gM11beCA9IDNdOwogICAgfSBzcGVjaWZpY19o\
    dW1pZGl0eV9tbDsKICAgIFN0cnVjdHVyZSB7CiAgICAgICAgRmxvYXQzMiBhaXJfdGVtcGVyYXR1cmVfbWxbdGltZSA9IDFdW2h5YnJpZCA9IDMxXVt5\
    ID0gM11beCA9IDNdOwogICAgfSBhaXJfdGVtcGVyYXR1cmVfbWw7CiAgICBTdHJ1Y3R1cmUgewogICAgICAgIEZsb2F0MzIgc3VyZmFjZV9haXJfcHJl\
    c3N1cmVbdGltZSA9IDFdW2hlaWdodCA9IDFdW3kgPSAzXVt4ID0gM107CiAgICB9IHN1cmZhY2VfYWlyX3ByZXNzdXJlOwp9IG1lcHMyNWVwc2FyY2hp\
    dmUvMjAyNy8wMS8wMS9tZXBzX2RldF9tbF8yMDI3MDEwMVQwNloubmNtbDsKCkRhdGE6CgAAAB8AAAAfQK3TOMAAAABAqcTdUAAAAECmHMvQAAAAQKLY\
    kBAAAABAn+jTIAAAAECa1xJwAAAAQJZwmCAAAABAkqcMMAAAAECO0VLgAAAAQIlI4sAAAABAhJexIAAAAECAow+IAAAAQHqlaPAAAABAdSFYIAAAAEBw\
    koAwAAAAQGmraaAAAABAY5eOUAAAAEBdZPwQAAAAQFWYSaAAAABATurnoAAAAEBFaMjAAAAAQDxdvsAAAABAMalG+AAAAEAkCeZoAAAAQBN/uyAAAAA/\
    /ErDIAAAAD/VjNmAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAfAAAAHz/mXkmAAAAAP+cdp7AAAAA/59NboAAAAD/ofyKAAAAA\
    P+kgxvAAAAA/6bgeYAAAAD/qRQbwAAAAP+rHqkAAAAA/60CyUAAAAD/rsNZAAAAAP+wYnsAAAAA/7HiO8AAAAD/s0SRgAAAAP+0i10AAAAA/7W4asAAA\
    AD/ts10gAAAAP+3zCLAAAAA/7i2DgAAAAD/uYzBgAAAAP+6UbyAAAAA/7sGdEAAAAD/u6xVwAAAAP+8RMgAAAAA/7zRLoAAAAD/vVLqgAAAAP+9y16AA\
    AAA/7478UAAAAD/vqYqQAAAAP+/C7XAAAAA/79uQQAAAAD/v899wAAAAAAABFwAAARc6RkeWOhj3ljqqucs6QkeWOgqLljqd6cs6Ma+WOhC3ljqYW8s6\
    atyNOiaAjTquckY6ZXCNOhQgjTquAEY6VqCNOgesjTqs0EY6gDvxOkpv4jqzH/E6gtvxOi2/4jq38/E6bv/iOhEf4jq6d/E6kAtpOm620jqoo2k6j69p\
    Oko+0jqvS2k6dkbSOiee0jrEy2k6p+DOOn0ZnDqGaM46ktzOOlrBnDqZHM46cnGcOjrpnDrlSM46tVkUOn6qKDpJmig6j60UOmNCKDqclRQ6cPIoOkG6\
    KDsDioo6qxySOoCgkjpE4SQ6koiSOnE5JDq7GJI6gkiSOkghJDsBGEk6qUU+OoxFPjpwOnw6pK0+OojRPjrFwT46nVk+Ol2afDrpwT46ylebOqs3mzqa\
    P5s6wVebOp9bmzrA25s6wqObOn0nNjr0g5s69n98OtRDfDqho3w64pt8Oq/7fDrfa3w65rd8OphzfDsOL747DjEYOvMGLzrTui87Ae8YOrmuLzsS5Rg6\
    /LYvOtCOLzs7oxg7HQSVOwOilTtM4pU7EI6VOt4VKjs0JJU7BMiVOzUylTte5JU7KHr2OxFQ9jtwmvY7GTD2OyRu9jte5vY7Haj2O2KG9jtqHPY7MD49\
    OyjOPTt8GD07HD49O1N2PTt6dj07U0Y9O29OPTtzIj07M6DNO1+CzTuB8mY7IybNO2wQzTuBZGY7cjjNO3dkzTt4us07NOS2O3zwtjuFSVs7Ozy2O3ba\
    tjuE8Vs7fFy2O348tjt8orY7OjqsO4NPVjuJCFY7YC6sO31ArDuIBVY7gQVWO4HUVjuCrVY7UY4AO4XwADuM3wA7eDoAO4DhADuKhAA7gwwAO4O0ADuI\
    JAA7aUosO4eCFjuQBBY7gPIWO4OGFjuNexY7hRMWO4UbFjuMDRY7cysrO4kclTuSlZU7gwiVO4UTlTuQxpU7hnSVO4ZTlTuO+ZU7d6JuO4oMNzuUnDc7\
    hJk3O4bANzuS6jc7h4E3O4g9NzuRVzc7erFGO4rOozuViKM7hbOjO4fkozuVLqM7iSejO4lUozuTHaM7fZtSO4vMqTuWgqk7hpepO4ltqTuXz6k7ieup\
    O4pPqTuUW6k7f3P0O4yt+juXRvo7h4X6O4qq+juZ4Po7irT6O4wI+juVwvo7gIcgO400IDuXtyA7iEEgO4uEIDubMyA7i2QgO41AIDuW+yA7gYoVO43B\
    FTuYMhU7iNgVO4xkFTucghU7jKMVO44pFTuX0RU7ghzxO46M8TuY4fE7iajxO42n8TueBvE7jUfxO4+T8TuYpvE7gsYqO48+KjuZgyo7ijoqO46YKjuf\
    TCo7jgoqO5CHKjuZ0So7g4mGO4/ghjuaD4Y7iuuGO493hjugdoY7jxGGO5HRhjualoY7hEodO5C0HTua9h07i9YdO5CeHTuhoh07kAAdO5LvHTubvx07\
    hWwAO5IbADucVAA7jXUAO5JnADujOwA7kZAAO5SlADudbQAAAAEXAAABF0ODTRxDg2ksQ4Mz/EODZ2xDg3X8Q4NVHEODgWxDg3F8Q4NuPEOD8iVDhCAl\
    Q4PqRUOEELVDhCm1Q4QK9UOEIPVDhC3lQ4QkBUOEkI9DhLkPQ4STb0OEpf9DhMAPQ4SxL0OErr9DhM1/Q4TNr0OFGFRDhTdEQ4UuhEOFImRDhT6kQ4VL\
    REOFMaRDhUykQ4VjFEOFgZxDhbCMQ4WyTEOFjXxDhbCMQ4XOzEOFrKxDhbMMQ4XT3EOF41BDhibgQ4YasEOF8TBDhhcQQ4YocEOGG9BDhg8gQ4YlQEOG\
    RfZDhozWQ4Zx9kOGTrZDhm5GQ4ZrdkOGeyZDhmvWQ4Z55kOGkMJDhtsiQ4a/gkOGqCJDhryiQ4a9gkOGybJDhs7yQ4bdMkOGx0pDhxRqQ4cQWkOG/vpD\
    hxD6Q4caikOHDQpDhzJqQ4c42kOHBKtDh0qrQ4dy60OHTmtDh3grQ4dsW0OHT7tDh4NLQ4eNi0OHSUBDh48wQ4ec8EOHmDBDh+CAQ4ehgEOHo5BDh6+A\
    Q4dVsEOHjspDh9kKQ4dTSkOH3UpDiBC6Q4e/KkOH86pDhxW6Q4eEikOH1YJDiAyiQ4ebUkOIJTJDh7pCQ4e1ckOH3rJDh0jiQ4fjEkOIHpJDiBeCQ4fx\
    wkOIcIJDh7giQ4fqwkOHxUJDh6IiQ4grMkOIZdNDiCJTQ4g7c0OIn3NDh/wzQ4g0Q0OIAMNDh+2TQ4hjg0OIn5NDiFbjQ4h/M0OIqHNDiEpzQ4h4w0OI\
    TANDiDHjQ4ib80OIw91DiJj9Q4i8HUOIq31DiJQtQ4i4bUOIkv1DiHM9Q4jXLUOI05lDiNi5Q4jxmUOIzwlDiNbpQ4j22UOI1qlDiLRZQ4kSiUOI8bJD\
    iRMiQ4kgwkOJBfJDiRjiQ4kykkOJFvJDiPLCQ4lKUkOJIl5DiVJOQ4lLHkOJPq5DiVBuQ4lpfkOJTn5DiS1eQ4mALkOJUtNDiYKDQ4l0c0OJdgNDiYdj\
    Q4mXA0OJhNNDiWajQ4myc0OJg7pDiawqQ4maqkOJp+pDibgqQ4nEmkOJu1pDiZYKQ4ndSkOJtJ9DieBvQ4nIH0OJ089Diem/Q4nyD0OJ5q9DicGPQ4oB\
    30OJ1r9Dig+/Q4nxL0OKAw9DihYfQ4oZ/0OKDm9DifGfQ4ovj0OJ/sRDijAkQ4oPlEOKK+RDijZEQ4o6hEOKNcRDihpEQ4pY9EOKKchDikm4Q4owCEOK\
    TAhDilf4Q4pZuEOKYYhDijlIQ4pxKEOKRhpDinJ6Q4pVakOKdHpDioDaQ4p62kOKe+pDimGKQ4qK+kOKZMVDipW1Q4p05UOKkyVDip+VQ4qZRUOKmrVD\
    inflQ4q1FUOKhtBDirEAQ4qLIEOKssBDirogQ4q1wEOKvcBDip4AQ4rFcEOKozVDissFQ4qo9UOK0YVDithFQ4rN5UOK1bVDircVQ4ripUOKvyRDiuR0\
    Q4q/FEOK7XRDivNUQ4rj1EOK7wRDitBkQ4r19AAAAAkAAAAJR79lHke/zN5Hvr2eR8AY3ke/wt5Hv0feR8ByHke/Sx5HwAte
    """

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
