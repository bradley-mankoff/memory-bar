import SwiftUI

@main
struct MemoryBarApp: App {
    @StateObject private var store = MemoryStore()

    var body: some Scene {
        MenuBarExtra {
            ContentView(store: store)
        } label: {
            Image(nsImage: store.barLabelImage)
        }
        .menuBarExtraStyle(.window)
    }
}
