import SwiftUI
import DXCore

@main
struct FMDXRadarApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            TabView {
                NowView()
                    .tabItem { Label("Dabar", systemImage: "antenna.radiowaves.left.and.right") }
                ForecastView()
                    .tabItem { Label("Prognozė", systemImage: "calendar") }
                SettingsView()
                    .tabItem { Label("Nustatymai", systemImage: "gearshape") }
            }
            .environmentObject(store)
            .onAppear {
                let old = store.snapshot.map { Date().timeIntervalSince($0.fetched) > 3 * 3600 } ?? true
                if old { store.refresh() }
            }
        }
    }
}
