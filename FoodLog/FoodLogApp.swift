import SwiftUI

@main
struct FoodLogApp: App {
    @State private var store = Store()
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("highlight") private var highlight = Highlight.orange

    var body: some Scene {
        WindowGroup {
            MainView(store: store)
                .tint(highlight.color)
                .preferredColorScheme(appearance.scheme)
        }
    }
}
