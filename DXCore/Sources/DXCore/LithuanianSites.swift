import Foundation

/// One place in Lithuania with FM transmitters
public struct TransmitterSite: Hashable, Sendable {
    public var place: Place
    /// false where only the town or village is known, not the mast
    public var exact: Bool
}

/// The places of the FM permit list of the regulator RRT, http://epaslaugos.rrt.lt/bc/RadioA.aspx, read on 30 December 2026.
/// A town with several masts has one entry, at its main mast; masts outside the town are listed apart, as RRT does.
/// The permit list has no coordinates. They come from RRT's map of television stations (arcgis.rrt.lt) where FM and
/// television share the mast, otherwise from the station list of zilionis.lt.
public enum LithuanianSites {
    static func site(_ name: String, _ genitive: String, _ lat: Double, _ lon: Double, exact: Bool = true) -> TransmitterSite {
        TransmitterSite(place: Place(name, genitive, lat, lon), exact: exact)
    }

    public static let all: [TransmitterSite] = [
        site("Alytus", "Alytaus", 54.3969, 24.0058),
        site("Alytus, Lelionys", "Alytaus, Lelionių", 54.4125, 24.1575),
        site("Anykščiai", "Anykščių", 55.5344, 25.1072, exact: false),
        site("Biržai", "Biržų", 56.2172, 24.7275),
        site("Dieveniškės", "Dieveniškių", 54.2106, 25.6486),
        site("Druskininkai", "Druskininkų", 53.9969, 23.9911),
        site("Ignalina", "Ignalinos", 55.3378, 26.1758),
        site("Jonava", "Jonavos", 55.0694, 24.2494),
        site("Joniškis", "Joniškio", 56.2125, 23.5753),
        site("Jurbarkas", "Jurbarko", 55.0869, 22.7689),
        site("Kalvarija", "Kalvarijos", 54.3964, 23.2250),
        site("Kaunas", "Kauno", 54.8942, 23.9367),
        site("Kaunas, Juragiai", "Kauno, Juragių", 54.8017, 23.7944),
        site("Kėdainiai", "Kėdainių", 55.2650, 23.9861),
        site("Kėdainiai, Krakės", "Kėdainių, Krakių", 55.4431, 23.6631),
        site("Klaipėda", "Klaipėdos", 55.6983, 21.1492),
        site("Klaipėda, Giruliai", "Klaipėdos, Girulių", 55.7683, 21.0969),
        site("Klaipėda, Perkūnai", "Klaipėdos, Perkūnų", 55.7356, 21.5061),
        site("Kybartai", "Kybartų", 54.6389, 22.7556, exact: false),
        site("Laukuva", "Laukuvos", 55.5758, 22.3428),
        site("Lazdijai", "Lazdijų", 54.1969, 23.5683),
        site("Marijampolė", "Marijampolės", 54.5292, 23.3531),
        site("Marijampolė, Daukšiai", "Marijampolės, Daukšių", 54.4956, 23.5767),
        site("Mažeikiai", "Mažeikių", 56.3028, 22.3389),
        site("Nida", "Nidos", 55.3050, 20.9992),
        site("Palanga", "Palangos", 55.9236, 21.0772),
        site("Panevėžys", "Panevėžio", 55.7289, 24.3614),
        site("Panevėžys, Pažagieniai", "Panevėžio, Pažagienių", 55.6961, 24.3856),
        site("Plungė", "Plungės", 55.9403, 21.8742),
        site("Raseiniai", "Raseinių", 55.3661, 23.1372),
        site("Raseiniai, Liktėnai", "Raseinių, Liktėnų", 55.3420, 23.3890, exact: false),
        site("Rokiškis", "Rokiškio", 55.9425, 25.5867),
        site("Skuodas", "Skuodo", 56.2614, 21.5294),
        site("Šiauliai", "Šiaulių", 55.9108, 23.2683),
        site("Šiauliai, Bubiai", "Šiaulių, Bubių", 55.8542, 23.1500),
        site("Šilutė, Šilmeižiai", "Šilutės, Šilmeižių", 55.3690, 21.5670, exact: false),
        site("Tauragė", "Tauragės", 55.2656, 22.2658),
        site("Telšiai", "Telšių", 55.9794, 22.2058),
        site("Telšiai, Liepkalnis", "Telšių, Liepkalnio", 56.0000, 22.2578),
        site("Tryškiai", "Tryškių", 56.0547, 22.5925),
        site("Ukmergė", "Ukmergės", 55.2281, 24.8267),
        site("Utena", "Utenos", 55.5067, 25.5778),
        site("Varėna", "Varėnos", 54.2161, 24.5917),
        site("Viešintos", "Viešintų", 55.6922, 24.9814),
        site("Vilnius", "Vilniaus", 54.6872, 25.2147),
        site("Visaginas", "Visagino", 55.6111, 26.4311),
        site("Visaginas, Karlos", "Visagino, Karlų", 55.5890, 26.5000, exact: false),
    ]
}
