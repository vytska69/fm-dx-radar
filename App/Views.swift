import SwiftUI
import DXCore

/// Status, error and the refresh button, shared by the first two tabs
struct StatusSection: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Section {
            // one button that stays in place, so VoiceOver does not lose its focus
            Button(store.busy ? (store.progress.isEmpty ? "Atnaujinu." : store.progress) : "Atnaujinti prognozę") {
                if !store.busy { store.refresh() }
            }
            if let e = store.error {
                Text(e)
            }
            if let n = store.locationNote {
                Text(n)
            }
            if let n = store.nearNote {
                Text(n)
            }
            if let n = store.hepburnNote {
                Text(n)
            }
            if let s = store.near {
                Text("MET Norway duomenys atsisiųsti \(Wording.age(since: s.fetched))")
            }
            if let s = store.snapshot {
                Text("F5LEN duomenys atsisiųsti \(Wording.age(since: s.fetched))")
            }
            if let s = store.hepburn {
                Text("Hepburn duomenys atsisiųsti \(Wording.age(since: s.fetched))")
            }
            if store.near == nil, store.snapshot == nil, store.hepburn == nil, !store.busy {
                Text("Duomenų dar nėra.")
            }
        }
    }
}

/// Everything known about one forecast step, as plain rows
struct StepRows: View {
    let a: StepAnalysis

    var body: some View {
        Section("Santrauka") {
            Text(Wording.headline(a))
            Text(Wording.home(a))
            if let p = a.peak {
                Text(Wording.peak(p, thresholds: a.thresholds))
            }
        }
        Section("Kryptys") {
            ForEach(a.directions) { d in
                Text(Wording.direction(d))
            }
        }
        Section("Lietuvos siųstuvai") {
            if let s = a.sites {
                NavigationLink(Wording.sites(s)) { SitesView(a: a) }
            } else {
                Text("Atnaujink prognozę, ir čia atsiras Lietuvos siųstuvai.")
            }
        }
        Section("Miestai") {
            ForEach(a.places) { p in
                Text(Wording.place(p))
            }
        }
    }
}

/// All Lithuanian transmitters of one forecast step
struct SitesView: View {
    let a: StepAnalysis

    var body: some View {
        List {
            Section(Wording.time(a.step.time)) {
                ForEach(a.sites ?? []) { p in
                    Text(Wording.place(p))
                }
            }
        }
        .navigationTitle("Lietuvos siųstuvai")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NowView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                if let c = store.current(store.near) {
                    Section("MET Norway laikas") {
                        Text(Wording.time(c.step.time))
                    }
                    StepRows(a: c)
                    Section("Geriausi laikai per artimiausias dienas pagal MET Norway") {
                        if store.nearBestTimes.isEmpty {
                            Text("Prognozė per visą laiką pagerėjimo nerodo.")
                        } else {
                            ForEach(store.nearBestTimes) { a in
                                NavigationLink(Wording.row(a)) { StepView(a: a) }
                            }
                        }
                    }
                } else {
                    Section("MET Norway") {
                        Text(store.nearBusy ? "Prognozė dar siunčiama." : "Duomenų nėra.")
                    }
                }
                Section("F5LEN dabar, tolimiems atstumams") {
                    if let c = store.current {
                        NavigationLink(Wording.row(c)) { StepView(a: c) }
                    } else {
                        Text(store.busy ? "F5LEN prognozė dar siunčiama." : "F5LEN duomenų nėra.")
                    }
                }
                Section("Hepburn dabar, tolimiems atstumams") {
                    if let h = store.current(store.hepburn) {
                        NavigationLink(Wording.row(h)) { StepView(a: h) }
                    } else {
                        Text(store.hepburnBusy ? "Hepburn žemėlapiai dar siunčiami." : (store.hepburnNote ?? store.hepburnLog))
                    }
                }
                if store.snapshot != nil {
                    Section("Geriausi laikai per artimiausias dienas pagal F5LEN") {
                        if store.bestTimes.isEmpty {
                            Text("Prognozė per visą laiką pagerėjimo nerodo.")
                        } else {
                            ForEach(store.bestTimes) { a in
                                NavigationLink(Wording.row(a)) { StepView(a: a) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tropo dabar")
            .refreshable { store.refresh() }
        }
    }
}

struct ForecastView: View {
    @EnvironmentObject var store: Store
    @State private var source = 0

    private var name: String { ["MET Norway", "F5LEN", "Hepburn"][source] }

    private var steps: [StepAnalysis] {
        switch source {
        case 0: return store.upcoming(store.near)
        case 1: return store.upcoming
        default: return store.upcoming(store.hepburn)
        }
    }

    private var empty: String {
        switch source {
        case 0: return store.nearBusy ? "MET Norway prognozė dar siunčiama." : "MET Norway duomenų nėra."
        case 1: return store.busy ? "F5LEN prognozė dar siunčiama." : "F5LEN duomenų nėra."
        default: return store.hepburnBusy ? "Hepburn žemėlapiai dar siunčiami." : (store.hepburnNote ?? store.hepburnLog)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                Section("Šaltinis") {
                    Picker("Šaltinis", selection: $source) {
                        Text("MET Norway").tag(0)
                        Text("F5LEN").tag(1)
                        Text("Hepburn").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                Section(name + " prognozės žingsniai") {
                    if steps.isEmpty {
                        Text(empty)
                    }
                    ForEach(steps) { a in
                        NavigationLink(Wording.row(a)) { StepView(a: a) }
                    }
                }
            }
            .navigationTitle("Prognozė")
        }
    }
}

struct StepView: View {
    let a: StepAnalysis

    var body: some View {
        List {
            StepRows(a: a)
        }
        .navigationTitle(Wording.time(a.step.time))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var lat = ""
    @State private var lon = ""
    @State private var message = ""

    /// Lithuanian writes and reads the decimal part after a comma
    func comma(_ v: Double) -> String {
        String(v).replacingOccurrences(of: ".", with: ",")
    }

    func parse(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mano vieta") {
                    Toggle("Imti dabartinę telefono vietą", isOn: Binding(
                        get: { store.useLocation },
                        set: { store.setUseLocation($0) }
                    ))
                    Text("Dabar skaičiuojama vietai: platuma \(comma(store.home.lat)), ilguma \(comma(store.home.lon)).")
                }
                Section("Vieta ranka") {
                    TextField("Platuma, pavyzdžiui 54,749", text: $lat)
                        .keyboardType(.numbersAndPunctuation)
                        .accessibilityLabel("Platuma laipsniais")
                    TextField("Ilguma, pavyzdžiui 23,49", text: $lon)
                        .keyboardType(.numbersAndPunctuation)
                        .accessibilityLabel("Ilguma laipsniais")
                    Button("Išsaugoti vietą ir atnaujinti") {
                        guard let a = parse(lat), let o = parse(lon), abs(a) <= 69, o >= -180, o <= 180 else {
                            message = "Netinkamos koordinatės. Platuma turi būti tarp minus 69 ir 69, ilguma tarp minus 180 ir 180."
                            store.say(message)
                            return
                        }
                        message = "Vieta išsaugota, telefono vieta išjungta."
                        store.setHome(Coordinate(lat: a, lon: o))
                        store.say(message)
                    }
                    if !message.isEmpty {
                        Text(message)
                    }
                }
                Section("Versija") {
                    Text("Programėlės versija \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "nežinoma").")
                }
                Section("Apie MET Norway duomenis") {
                    Text("Tai pagrindinė prognozė. Ji skaičiuojama iš Šiaurės šalių orų modelio MEPS, kurį viešai skelbia Norvegijos meteorologijos institutas. Modelis turi daug plonų oro sluoksnių, todėl gali parodyti ir tokius, kurių F5LEN ir Hepburn nerodo. Jis irgi gali suklysti arba plono sluoksnio neparodyti.")
                    Text("Kryptys vertinamos iki 400 km. Jei parašyta „iki 400 km“, geros sąlygos gali tęstis ir toliau. Prognozė siekia iki 66 valandų nuo modelio skaičiavimo pradžios.")
                    Text("Skaičius rodo, kaip stipriai bangas lenkia stipriausias sluoksnis iki 2 km aukščio. Normaliame ore jis apie 40. Nuo 55 silpnas, nuo 67 vidutinis, nuo 79 geras, nuo 100 stiprus, nuo 130 labai stiprus, nuo 157 bangolaidis.")
                    Text("Tai prognozė, ne stebėjimas.")
                    Link("Atidaryti MET Norway duomenų puslapį", destination: MepsClient.pageURL)
                }
                Section("Apie F5LEN duomenis") {
                    Text("Skaičiai imami iš F5LEN pasaulinės lūžio rodiklio prognozės, tropo.f5len.org. Ji atnaujinama keturis kartus per parą ir siekia apie penkias dienas.")
                    Text("Lygių ribos yra F5LEN žemėlapio spalvų ribos: 45, 55, 60, 70, 110 ir 157. Žodinius lygių pavadinimus sugalvojo ši programėlė, ne F5LEN.")
                    Text("Kryptis laikoma gera iki to atstumo, kuriame trys ketvirtadaliai kelio pasiekia nurodytą lygį.")
                    Text("Tai prognozė, ne stebėjimas. Naudojama tik asmeniškai.")
                    Link("Atidaryti F5LEN puslapį", destination: F5LENClient.pageURL)
                }
                Section("Apie Lietuvos siųstuvus") {
                    Text("Vietų sąrašas yra iš RRT FM leidimų, 2026 m. gruodžio 30 d. Bokštų koordinatės yra iš RRT televizijos stočių žemėlapio ir Sigito Žilionio stočių sąrašo.")
                    Text("Apytikslės vietos, kur žinomas tik miestas ar kaimas, o ne bokštas: \(LithuanianSites.all.filter { !$0.exact }.map { $0.place.name }.joined(separator: "; ")).")
                    Text("MET Norway duomenis programėlė ima maždaug kas 20 km, o F5LEN tinklelis yra maždaug 28 km, todėl labai artimų siųstuvų reikšmės dažnai sutampa. Iki maždaug 150 km stotis gali sustiprėti ir be tropo, to prognozė neparodo.")
                }
                Section("Apie Hepburn duomenis") {
                    Text("Hepburn Tropo Index žemėlapių autorius yra William Hepburn, DX Info Centre, dxinfocentre.com. Programėlė atsisiunčia Rytų Europos žemėlapius ir iš spalvų nustato indeksą tavo vietai ir kryptims.")
                    Text("Kol kas pažįstu tris spalvas: indeksus 1, 2 ir 3. Ryškesnės spalvos skaitomos kaip indeksas 4, nors tikras indeksas gali būti didesnis.")
                    Text("Lygių žodžiai: indeksas 1 ir 2 silpnas, 3 vidutinis, 4 geras, 5 ir 6 stiprus, 7 ir 8 labai stiprus, nuo 9 ypač stiprus.")
                    Text("Paskutinis siuntimas. \(store.hepburnLog)")
                    Link("Atidaryti Hepburn puslapį", destination: HepburnMap.pageURL)
                }
            }
            .navigationTitle("Nustatymai")
            .onAppear {
                lat = comma(store.home.lat)
                lon = comma(store.home.lon)
            }
        }
    }
}
