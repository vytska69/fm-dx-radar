import SwiftUI
import DXCore

@main
struct FMDXRadarApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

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
            .onAppear { store.wake() }
            .onChange(of: phase) { p in
                if p == .active { store.wake() }
            }
        }
    }
}
