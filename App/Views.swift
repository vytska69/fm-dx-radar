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
                Text(Wording.peak(p))
            }
        }
        Section("Kryptys") {
            ForEach(a.directions) { d in
                Text(Wording.direction(d))
            }
        }
        Section("Miestai") {
            ForEach(a.places) { p in
                Text(Wording.place(p))
            }
        }
    }
}

struct NowView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                if let c = store.current {
                    Section("Laikas") {
                        Text(Wording.time(c.step.time))
                    }
                    StepRows(a: c)
                }
                if store.snapshot != nil {
                    Section("Geriausi laikai per artimiausias dienas") {
                        if store.bestTimes.isEmpty {
                            Text("Per visą prognozės laiką pagerėjimo nenumatoma.")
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

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                Section("Visi prognozės žingsniai") {
                    ForEach(store.upcoming) { a in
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
                Section("Apie duomenis") {
                    Text("Skaičiai imami iš F5LEN pasaulinės lūžio rodiklio prognozės, tropo.f5len.org. Ji atnaujinama keturis kartus per parą ir siekia apie penkias dienas.")
                    Text("Lygių ribos yra F5LEN žemėlapio spalvų ribos: 45, 55, 60, 70, 110 ir 157. Žodinius lygių pavadinimus sugalvojo ši programėlė, ne F5LEN.")
                    Text("Kryptis laikoma gera iki to atstumo, kuriame trys ketvirtadaliai kelio pasiekia nurodytą lygį.")
                    Text("Tai prognozė, ne stebėjimas. Naudojama tik asmeniškai.")
                    Link("Atidaryti F5LEN puslapį", destination: F5LENClient.pageURL)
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
