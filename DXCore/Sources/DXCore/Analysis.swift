import Foundation

/// Bands of the F5LEN value. The limits are the colour stops of the author's own map;
/// the words that go with them are ours, he publishes none for this grid.
public enum TropoLevel: Int, Codable, Comparable, CaseIterable, Sendable {
    case none = 0, weak, moderate, good, strong, veryStrong, duct

    public static let thresholds: [Float] = [45, 55, 60, 70, 110, 157]

    public init(value: Float, thresholds: [Float] = TropoLevel.thresholds) {
        var n = 0
        for t in thresholds.prefix(6) where value >= t { n += 1 }
        self = TropoLevel(rawValue: n) ?? .none
    }

    public static func < (a: TropoLevel, b: TropoLevel) -> Bool { a.rawValue < b.rawValue }
}

public struct DirectionResult: Codable, Hashable, Sendable, Identifiable {
    /// 0 north, 1 north-east, ... 7 north-west
    public var sector: Int
    public var level: TropoLevel
    /// How far the level holds, 0 when there is none
    public var reachKm: Int
    /// The value that three quarters of the path reach or exceed
    public var typical: Float?
    public var id: Int { sector }

    public init(sector: Int, level: TropoLevel, reachKm: Int, typical: Float?) {
        self.sector = sector
        self.level = level
        self.reachKm = reachKm
        self.typical = typical
    }
}

public struct PlaceResult: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var genitive: String
    public var distanceKm: Double
    public var sector: Int
    public var level: TropoLevel
    public var typical: Float
    public var id: String { name }

    public init(name: String, genitive: String, distanceKm: Double, sector: Int, level: TropoLevel, typical: Float) {
        self.name = name
        self.genitive = genitive
        self.distanceKm = distanceKm
        self.sector = sector
        self.level = level
        self.typical = typical
    }
}

public struct Peak: Codable, Hashable, Sendable {
    public var value: Float
    public var coordinate: Coordinate
    public var distanceKm: Double
    public var sector: Int
    /// Genitive of a known place within 250 km
    public var near: String?

    public init(value: Float, coordinate: Coordinate, distanceKm: Double, sector: Int, near: String?) {
        self.value = value
        self.coordinate = coordinate
        self.distanceKm = distanceKm
        self.sector = sector
        self.near = near
    }
}

public struct StepAnalysis: Codable, Hashable, Sendable, Identifiable {
    public var step: ForecastStep
    public var home: Float?
    public var directions: [DirectionResult]
    public var places: [PlaceResult]
    public var peak: Peak?
    /// Level limits of the source; nil means those of F5LEN
    public var scale: [Float]?
    /// Lithuanian transmitters, the improved ones first, then by distance; nil in results saved by older versions
    public var sites: [PlaceResult]?
    public var id: String { step.file }

    public var thresholds: [Float] { scale ?? TropoLevel.thresholds }

    public init(step: ForecastStep, home: Float?, directions: [DirectionResult], places: [PlaceResult], peak: Peak?,
                scale: [Float]? = nil, sites: [PlaceResult]? = nil) {
        self.scale = scale
        self.sites = sites
        self.step = step
        self.home = home
        self.directions = directions
        self.places = places
        self.peak = peak
    }

    public var best: DirectionResult? {
        directions.max { ($0.level, $0.reachKm) < ($1.level, $1.reachKm) }
    }

    /// Orders steps: level first, then reach
    public var score: Int {
        guard let b = best else { return 0 }
        return b.level.rawValue * 10_000 + b.reachKm
    }
}

public enum Analyzer {
    public static let sampleStepKm = 25.0
    public static let reachesKm: [Int] = [50, 100, 150, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200]
    public static let peakRadiusKm = 1000.0
    public static let placeRangeKm: ClosedRange<Double> = 150 ... 1300

    /// The value that three quarters of the samples along a great circle path reach or exceed.
    /// nil when the path leaves the data.
    public static func typical<F: Field>(_ w: F, from a: Coordinate, bearing: Double, distanceKm: Double, stepKm: Double = sampleStepKm) -> Float? {
        var values: [Float] = []
        var d = 0.0
        while d <= distanceKm + 0.001 {
            guard let v = w.value(at: Geo.destination(from: a, bearing: bearing, distanceKm: d)) else { return nil }
            values.append(v)
            d += stepKm
        }
        guard !values.isEmpty else { return nil }
        values.sort()
        return values[values.count / 4]
    }

    public static func direction<F: Field>(_ w: F, home: Coordinate, sector: Int,
                                           thresholds: [Float] = TropoLevel.thresholds, maxReachKm: Int = 1200) -> DirectionResult {
        var best = DirectionResult(sector: sector, level: .none, reachKm: 0, typical: nil)
        for reach in reachesKm where reach <= maxReachKm {
            guard let t = typical(w, from: home, bearing: Double(sector) * 45, distanceKm: Double(reach)) else { break }
            let level = TropoLevel(value: t, thresholds: thresholds)
            // without enhancement the value of the first 200 km is told
            if best.level == .none, reach <= 200 { best.typical = t }
            if level > .none, level >= best.level {
                best = DirectionResult(sector: sector, level: level, reachKm: reach, typical: t)
            }
        }
        return best
    }

    /// The highest value on a quarter degree grid around home; of equal ones the nearest
    public static func peak<F: Field>(_ w: F, home: Coordinate, places: [Place]) -> Peak? {
        let step = 0.25
        let latSpan = peakRadiusKm / 111.0
        var bestValue: Float = -Float.infinity
        var bestDistance = Double.infinity
        var bestPoint: Coordinate?
        var lat = ((home.lat - latSpan) / step).rounded() * step
        while lat <= home.lat + latSpan {
            let lonSpan = min(180.0, latSpan / max(0.05, cos(lat * Double.pi / 180)))
            var lon = ((home.lon - lonSpan) / step).rounded() * step
            while lon <= home.lon + lonSpan {
                let c = Coordinate(lat: lat, lon: lon)
                if let v = w.value(at: c), v >= bestValue {
                    let d = Geo.distanceKm(home, c)
                    if d <= peakRadiusKm, v > bestValue || d < bestDistance {
                        bestValue = v
                        bestDistance = d
                        bestPoint = c
                    }
                }
                lon += step
            }
            lat += step
        }
        guard let point = bestPoint else { return nil }
        var near: String?
        var nearDistance = 250.0
        for p in places {
            let d = Geo.distanceKm(point, p.coordinate)
            if d < nearDistance {
                nearDistance = d
                near = p.genitive
            }
        }
        return Peak(value: bestValue, coordinate: point, distanceKm: Geo.distanceKm(home, point),
                    sector: Geo.sector(ofBearing: Geo.bearing(from: home, to: point)), near: near)
    }

    /// Every site at any distance. Short paths are sampled more densely, so that both ends count.
    static func sites<F: Field>(_ w: F, home: Coordinate, thresholds: [Float]) -> [PlaceResult] {
        var found: [PlaceResult] = []
        for s in LithuanianSites.all {
            let p = s.place
            let d = Geo.distanceKm(home, p.coordinate)
            let b = Geo.bearing(from: home, to: p.coordinate)
            let step = max(1, min(sampleStepKm, d / 4))
            guard let t = typical(w, from: home, bearing: b, distanceKm: d, stepKm: step) else { continue }
            found.append(PlaceResult(name: p.name, genitive: p.genitive, distanceKm: d, sector: Geo.sector(ofBearing: b),
                                     level: TropoLevel(value: t, thresholds: thresholds), typical: t))
        }
        return found.sorted { a, b in
            a.level != b.level ? a.level > b.level : a.distanceKm < b.distanceKm
        }
    }

    public static func analyze<F: Field>(step: ForecastStep, window w: F, home: Coordinate, places: [Place],
                                         scale: [Float]? = nil, maxReachKm: Int = 1200) -> StepAnalysis {
        let thresholds = scale ?? TropoLevel.thresholds
        var directions: [DirectionResult] = []
        for sector in 0 ..< 8 {
            directions.append(direction(w, home: home, sector: sector, thresholds: thresholds, maxReachKm: maxReachKm))
        }
        var found: [PlaceResult] = []
        for p in places {
            let d = Geo.distanceKm(home, p.coordinate)
            guard placeRangeKm.contains(d) else { continue }
            let b = Geo.bearing(from: home, to: p.coordinate)
            guard let t = typical(w, from: home, bearing: b, distanceKm: d) else { continue }
            found.append(PlaceResult(name: p.name, genitive: p.genitive, distanceKm: d, sector: Geo.sector(ofBearing: b),
                                     level: TropoLevel(value: t, thresholds: thresholds), typical: t))
        }
        found.sort { a, b in
            if a.level != b.level { return a.level > b.level }
            if a.typical != b.typical { return a.typical > b.typical }
            return a.distanceKm < b.distanceKm
        }
        return StepAnalysis(step: step, home: w.value(at: home), directions: directions, places: found,
                            peak: peak(w, home: home, places: places), scale: scale,
                            sites: sites(w, home: home, thresholds: thresholds))
    }
}
