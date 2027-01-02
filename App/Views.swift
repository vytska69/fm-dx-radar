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
            if let n = store.hepburnNote {
                Text(n)
            }
            if let s = store.snapshot {
                Text("Šaltinis: F5LEN. Duomenys atsisiųsti \(Wording.age(since: s.fetched))")
            } else if !store.busy {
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
                Section("Išmatuota oro balionais") {
                    ForEach(store.balloons ?? []) { b in
                        Text(Wording.sounding(b))
                    }
                    if let n = store.balloonNote {
                        Text(n)
                    } else if store.balloons == nil {
                        Text("Matavimų dar nėra.")
                    }
                }
                if let c = store.current {
                    Section("F5LEN laikas") {
                        Text(Wording.time(c.step.time))
                    }
                    StepRows(a: c)
                }
                Section("Hepburn dabar") {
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

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                Section("Šaltinis") {
                    Picker("Šaltinis", selection: $source) {
                        Text("F5LEN").tag(0)
                        Text("Hepburn").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                Section(source == 0 ? "F5LEN prognozės žingsniai" : "Hepburn prognozės žingsniai") {
                    let steps = source == 0 ? store.upcoming : store.upcoming(store.hepburn)
                    if steps.isEmpty {
                        Text(source == 0 ? "F5LEN duomenų nėra." : (store.hepburnBusy ? "Hepburn žemėlapiai dar siunčiami." : (store.hepburnNote ?? store.hepburnLog)))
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
                Section("Apie duomenis") {
                    Text("Skaičiai imami iš F5LEN pasaulinės lūžio rodiklio prognozės, tropo.f5len.org. Ji atnaujinama keturis kartus per parą ir siekia apie penkias dienas.")
                    Text("Lygių ribos yra F5LEN žemėlapio spalvų ribos: 45, 55, 60, 70, 110 ir 157. Žodinius lygių pavadinimus sugalvojo ši programėlė, ne F5LEN.")
                    Text("Kryptis laikoma gera iki to atstumo, kuriame trys ketvirtadaliai kelio pasiekia nurodytą lygį.")
                    Text("Tai prognozė, ne stebėjimas. Naudojama tik asmeniškai.")
                    Link("Atidaryti F5LEN puslapį", destination: F5LENClient.pageURL)
                }
                Section("Apie balionų matavimus") {
                    Text("Meteorologiniai balionai išmatuoja tikrą orą, todėl kartais parodo sluoksnį, kurio prognozė nemato. Kaune balionas kyla kartą per dieną, 12 valandą pasaulio laiku. Rodomos dvi artimiausios stotys ir pastarosios dienos.")
                    Text("Sluoksnis tinka tik balionui ir tam laikui. Jis reiškia, kad stotys gali praeiti geriau, o ne kad tikrai praeis.")
                    Text("Stiprumas skaičiuojamas iš lūžio rodiklio kritimo kylant aukštyn. Vienam kilometrui: nuo 55 silpnas, nuo 79 stiprus, nuo 157 bangolaidis.")
                    Link("Atidaryti balionų matavimų puslapį", destination: SoundingClient.pageURL)
                }
                Section("Apie Lietuvos siųstuvus") {
                    Text("Vietų sąrašas yra iš RRT FM leidimų, 2026 m. gruodžio 30 d. Bokštų koordinatės yra iš RRT televizijos stočių žemėlapio ir Sigito Žilionio stočių sąrašo.")
                    Text("Apytikslės vietos, kur žinomas tik miestas ar kaimas, o ne bokštas: \(LithuanianSites.all.filter { !$0.exact }.map { $0.place.name }.joined(separator: "; ")).")
                    Text("F5LEN tinklelis yra maždaug 28 km, todėl labai artimų siųstuvų reikšmės dažnai sutampa. Iki maždaug 150 km stotis gali sustiprėti ir be tropo, to prognozė neparodo.")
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
