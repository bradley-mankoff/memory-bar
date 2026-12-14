import AppKit
import BarKitUI
import SwiftUI

/// The app draws through bar-kit: `BarLabelView` is the Bar label,
/// showing the Bar label text in its green, yellow or red color, and
/// `BarPopupView` is the popup — the eight figures, the searchable
/// process list largest first, the "Sizes approximate" note, the
/// "Read <time>" line and bar-kit's "Updated <time>" line — with
/// memory-bar's own Refresh and Quit buttons as its footer. Both draw
/// the one Bar Snapshot the store hands bar-kit's model after every
/// refresh, the same value saved to the Snapshot file.
@main
struct MemoryBarApp: App {
    /// Owns the store for the app's life. An `@StateObject` holder rather
    /// than `@State`: in the macOS 27 SDK `@State` is a macro whose plugin
    /// ships only inside Xcode.app, so a Mac with only the Command Line
    /// Tools — all `install.sh` asks for — cannot build it (verified: the
    /// Command Line Tools build fails on `@State` with "plugin for module
    /// 'SwiftUIMacros' not found"). `@StateObject` is a property wrapper,
    /// not a macro, so it builds with either toolchain.
    @StateObject private var storeOwner = MemoryStoreOwner()

    var body: some Scene {
        let store = storeOwner.store
        return MenuBarExtra {
            MemoryPopupView(model: store.snapshotModel) {
                HStack(spacing: 6) {
                    Button("Refresh") { Task { await store.refresh(forceTopSample: true) } }
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
        } label: {
            BarLabelView(model: store.snapshotModel)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Holds the one `MemoryStore` so `@StateObject` can own its lifetime.
/// The holder publishes nothing: bar-kit's model is the published value
/// the views observe, so `MemoryStore` itself need not conform to
/// `ObservableObject` as an empty shell.
@MainActor
private final class MemoryStoreOwner: ObservableObject {
    let store = MemoryStore()
}
