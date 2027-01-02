import Foundation

/// Everything the app says, in Lithuanian, written to be heard rather than seen
public enum Wording {
    public static func level(_ l: TropoLevel) -> String {
        switch l {
        case .none: return "pagerėjimo nėra"
        case .weak: return "silpnas"
        case .moderate: return "vidutinis"
        case .good: return "geras"
        case .strong: return "stiprus"
        case .veryStrong: return "labai stiprus"
        case .duct: return "ypač stiprus, bangolaidis"
        }
    }

    public static let sectorNames = ["Šiaurė", "Šiaurės rytai", "Rytai", "Pietryčiai", "Pietūs", "Pietvakariai", "Vakarai", "Šiaurės vakarai"]
    public static let sectorTowards = ["į šiaurę", "į šiaurės rytus", "į rytus", "į pietryčius", "į pietus", "į pietvakarius", "į vakarus", "į šiaurės vakarus"]

    static func sectorIndex(_ s: Int) -> Int { ((s % 8) + 8) % 8 }

    public static func km(_ d: Double) -> String {
        d < 100 ? "\(Int(d.rounded())) km" : "\(Int((d / 10).rounded()) * 10) km"
    }

    public static func number(_ v: Float) -> String {
        "\(Int(v.rounded()))"
    }

    public static func home(_ a: StepAnalysis) -> String {
        guard let v = a.home else { return "Tavo vietai duomenų nėra." }
        let l = TropoLevel(value: v, thresholds: a.thresholds)
        if l == .none { return "Tavo vietoje reikšmė \(number(v)), pagerėjimo nėra." }
        return "Tavo vietoje reikšmė \(number(v)), lygis \(level(l))."
    }

    public static func direction(_ d: DirectionResult) -> String {
        let name = sectorNames[sectorIndex(d.sector)]
        if d.level == .none {
            if let t = d.typical { return "\(name): pagerėjimo nėra, reikšmė apie \(number(t))." }
            return "\(name): duomenų nėra."
        }
        return "\(name): lygis \(level(d.level)) iki \(d.reachKm) km."
    }

    public static func place(_ p: PlaceResult) -> String {
        let where_ = "Iki \(p.genitive), \(km(p.distanceKm)) \(sectorTowards[sectorIndex(p.sector)])"
        if p.level == .none { return "\(where_): pagerėjimo nėra, reikšmė apie \(number(p.typical))." }
        return "\(where_): lygis \(level(p.level)), reikšmė apie \(number(p.typical))."
    }

    /// One sentence about all Lithuanian transmitters
    public static func sites(_ list: [PlaceResult]) -> String {
        guard let first = list.first else { return "Lietuvos siųstuvams duomenų nėra." }
        let good = list.filter { $0.level > .none }.count
        if good == 0 { return "Lietuvos siųstuvai, vietų \(list.count): pagerėjimo nėra nė iki vieno." }
        return "Lietuvos siųstuvai: pagerėjimas iki \(good) iš \(list.count). Geriausias iki \(first.genitive), \(km(first.distanceKm)), lygis \(level(first.level))."
    }

    public static func peak(_ p: Peak, thresholds: [Float] = TropoLevel.thresholds) -> String {
        let l = TropoLevel(value: p.value, thresholds: thresholds)
        var s = "Didžiausia reikšmė 1000 km spinduliu yra \(number(p.value)), \(l == .none ? level(l) : "lygis " + level(l)). "
        if p.distanceKm < 5 {
            s += "Ji yra tavo vietoje"
        } else {
            s += "Ji yra už \(km(p.distanceKm)) \(sectorTowards[sectorIndex(p.sector)])"
            if let n = p.near { s += ", netoli \(n)" }
        }
        return s + "."
    }

    /// One sentence about the best direction
    public static func headline(_ a: StepAnalysis) -> String {
        guard let b = a.best, b.level > .none else { return "Prognozė pagerėjimo nerodo nė viena kryptimi." }
        return "Geriausia kryptis \(sectorTowards[sectorIndex(b.sector)]): lygis \(level(b.level)) iki \(b.reachKm) km."
    }

    /// What a balloon found, without the time
    public static func layer(_ s: Sounding) -> String {
        func metres(_ h: Double) -> Int { Int((h / 10).rounded()) * 10 }
        let heights = "nuo \(metres(s.bottom)) iki \(metres(s.top)) m aukštyje"
        switch s.bending {
        case .normal: return "bangas lenkiančio sluoksnio iki 2 km aukščio nerasta."
        case .weak: return "silpnas bangas lenkiantis sluoksnis \(heights). Tolimesnės stotys gali praeiti šiek tiek geriau."
        case .strong: return "stiprus bangas lenkiantis sluoksnis \(heights). Tolimesnės stotys gali praeiti geriau."
        case .duct: return "labai stiprus sluoksnis, bangolaidis, \(heights). Tolimos stotys gali praeiti daug geriau."
        }
    }

    public static func sounding(_ s: Sounding, zone: TimeZone = .current) -> String {
        "\(s.station), \(time(s.time, zone: zone)): \(layer(s))"
    }

    static func formatter(_ format: String, _ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "lt_LT")
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    /// "antradienis, gruodžio 29 d., 21 val."
    public static func time(_ d: Date, zone: TimeZone = .current) -> String {
        formatter("EEEE, MMMM d 'd.', H 'val.'", zone).string(from: d)
    }

    public static func row(_ a: StepAnalysis, zone: TimeZone = .current) -> String {
        "\(time(a.step.time, zone: zone)) \(headline(a))"
    }

    public static func age(since: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(since) / 60))
        if minutes < 1 { return "ką tik" }
        if minutes < 60 { return "prieš \(minutes) min." }
        let hours = minutes / 60
        if hours < 48 { return "prieš \(hours) val. \(minutes % 60) min." }
        return "prieš \(hours / 24) d."
    }
}
