import SwiftUI

@main
struct FoodLogApp: App {
    @State private var store = Store()
    @State private var unlock = Unlock()
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if unlock.open { MainView(store: store).environment(unlock) }
                else { LockedView(unlock: unlock, store: store) }
            }
            .task { await unlock.watch() }
            .onChange(of: phase) {
                store.updateWidgets()       // on the way out too, with what was just logged
                if phase == .active { Task { await unlock.refresh() } }
            }
            .tint(.accent).environment(\.theme, Look.shared.theme)
            .onAppear { Look.shared.dress() }
            .preferredColorScheme(appearance.scheme)
        }
    }
}
