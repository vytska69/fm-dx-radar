import Foundation

public struct Place: Codable, Hashable, Sendable {
    public var name: String
    /// The form that follows "iki" and "netoli"
    public var genitive: String
    public var coordinate: Coordinate

    public init(_ name: String, _ genitive: String, _ lat: Double, _ lon: Double) {
        self.name = name
        self.genitive = genitive
        self.coordinate = Coordinate(lat: lat, lon: lon)
    }
}

public enum Places {
    public static let all: [Place] = [
        Place("Ryga", "Rygos", 56.95, 24.11),
        Place("Liepoja", "Liepojos", 56.51, 21.01),
        Place("Daugpilis", "Daugpilio", 55.87, 26.54),
        Place("Talinas", "Talino", 59.44, 24.75),
        Place("Tartu", "Tartu", 58.38, 26.72),
        Place("Helsinkis", "Helsinkio", 60.17, 24.94),
        Place("Turku", "Turku", 60.45, 22.27),
        Place("Sankt Peterburgas", "Sankt Peterburgo", 59.94, 30.31),
        Place("Maskva", "Maskvos", 55.75, 37.62),
        Place("Minskas", "Minsko", 53.90, 27.57),
        Place("Brestas", "Bresto", 52.10, 23.70),
        Place("Kijevas", "Kijevo", 50.45, 30.52),
        Place("Lvovas", "Lvovo", 49.84, 24.03),
        Place("Karaliaučius", "Karaliaučiaus", 54.71, 20.51),
        Place("Gdanskas", "Gdansko", 54.35, 18.65),
        Place("Olštynas", "Olštyno", 53.78, 20.48),
        Place("Balstogė", "Balstogės", 53.13, 23.16),
        Place("Varšuva", "Varšuvos", 52.23, 21.01),
        Place("Liublinas", "Liublino", 51.25, 22.57),
        Place("Krokuva", "Krokuvos", 50.06, 19.94),
        Place("Poznanė", "Poznanės", 52.41, 16.93),
        Place("Vroclavas", "Vroclavo", 51.11, 17.03),
        Place("Ščecinas", "Ščecino", 53.43, 14.55),
        Place("Berlynas", "Berlyno", 52.52, 13.40),
        Place("Rostokas", "Rostoko", 54.09, 12.14),
        Place("Hamburgas", "Hamburgo", 53.55, 9.99),
        Place("Praha", "Prahos", 50.08, 14.44),
        Place("Viena", "Vienos", 48.21, 16.37),
        Place("Budapeštas", "Budapešto", 47.50, 19.04),
        Place("Kopenhaga", "Kopenhagos", 55.68, 12.57),
        Place("Bornholmas", "Bornholmo", 55.10, 14.70),
        Place("Malmė", "Malmės", 55.60, 13.00),
        Place("Kalmaras", "Kalmaro", 56.66, 16.36),
        Place("Gotlandas", "Gotlando", 57.64, 18.30),
        Place("Stokholmas", "Stokholmo", 59.33, 18.07),
        Place("Geteborgas", "Geteborgo", 57.71, 11.97),
        Place("Sundsvalis", "Sundsvalio", 62.39, 17.31),
        Place("Oslas", "Oslo", 59.91, 10.75),
        Place("Vilnius", "Vilniaus", 54.69, 25.28),
        Place("Klaipėda", "Klaipėdos", 55.71, 21.13),
        Place("Kaunas", "Kauno", 54.90, 23.90),
    ]
}
