import Foundation

public struct Coordinate: Codable, Equatable, Hashable, Sendable {
    public var lat: Double
    public var lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public enum Geo {
    public static let earthRadiusKm = 6371.0

    static func rad(_ d: Double) -> Double { d * Double.pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / Double.pi }

    public static func distanceKm(_ a: Coordinate, _ b: Coordinate) -> Double {
        let p1 = rad(a.lat)
        let p2 = rad(b.lat)
        let dp = p2 - p1
        let dl = rad(b.lon - a.lon)
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadiusKm * asin(min(1, sqrt(h)))
    }

    /// Degrees clockwise from north, 0 ..< 360
    public static func bearing(from a: Coordinate, to b: Coordinate) -> Double {
        let p1 = rad(a.lat)
        let p2 = rad(b.lat)
        let dl = rad(b.lon - a.lon)
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let t = deg(atan2(y, x))
        return t < 0 ? t + 360 : t
    }

    /// The point reached along a great circle that leaves `a` at `bearing`
    public static func destination(from a: Coordinate, bearing: Double, distanceKm: Double) -> Coordinate {
        let p1 = rad(a.lat)
        let l1 = rad(a.lon)
        let t = rad(bearing)
        let x = distanceKm / earthRadiusKm
        let p2 = asin(sin(p1) * cos(x) + cos(p1) * sin(x) * cos(t))
        let l2 = l1 + atan2(sin(t) * sin(x) * cos(p1), cos(x) - sin(p1) * sin(p2))
        var lon = deg(l2)
        while lon > 180 { lon -= 360 }
        while lon < -180 { lon += 360 }
        return Coordinate(lat: deg(p2), lon: lon)
    }

    /// 0 north, 1 north-east, ... 7 north-west
    public static func sector(ofBearing bearing: Double) -> Int {
        var b = (bearing + 22.5).truncatingRemainder(dividingBy: 360)
        if b < 0 { b += 360 }
        return min(7, Int(b / 45))
    }
}
