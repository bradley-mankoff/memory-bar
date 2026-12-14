import AppKit
import BarKitUI
import SwiftUI

/// The popup: bar-kit's `BarPopupView` drawn from the one model, with
/// memory-bar's own Refresh and Quit buttons as its footer, fitted to
/// the height its content needs right now.
///
/// The window `MenuBarExtra` makes only ever grows to the tallest
/// content it has shown. When the Search field narrows the process
/// list, the shorter popup would otherwise sit vertically centred in
/// that leftover height, with an empty band between the menu bar and
/// the "Memory" heading and another below the footer. So the content
/// is pinned to the top of the window while it is taller than the
/// content, and `PopupFit` asks AppKit to resize the window to the
/// measured height, keeping the window's top edge — the one under the
/// menu bar — where it was. (archon-bar's `RunsView` fits its
/// `MenuBarExtra` window the same way, for the same reason.)
struct MemoryPopupView<Footer: View>: View {
    /// The height the popup's content measured, for `PopupFit` to fit
    /// the window to. An `ObservableObject` rather than `@State`
    /// because in the macOS 27 SDK `@State` is a macro whose plugin
    /// ships only inside Xcode.app, so a Mac with only the Command
    /// Line Tools cannot build it. `@StateObject` and `@Published`
    /// are property wrappers, not macros, so they build with either
    /// toolchain (the reason archon-bar gives for its `MenuMeasurement`).
    @StateObject private var measurement = PopupMeasurement()
    @ObservedObject private var model: BarSnapshotModel
    private let footer: () -> Footer

    init(model: BarSnapshotModel, @ViewBuilder footer: @escaping () -> Footer) {
        self.model = model
        self.footer = footer
    }

    var body: some View {
        BarPopupView(model: model, footer: footer)
            // Measure the popup itself, as it is laid out: the figures,
            // the process list as filtered, and the footer.
            .overlay(
                GeometryReader { geometry in
                    Color.clear.preference(key: PopupHeight.self, value: geometry.size.height)
                }
                .allowsHitTesting(false)
            )
            .onPreferenceChange(PopupHeight.self) { measurement.height = $0 }
            // While the window is still taller than the popup, the
            // content sits at its top rather than floating centred,
            // until `PopupFit` takes the extra height away.
            .frame(maxHeight: .infinity, alignment: .top)
            .background(PopupFit(height: measurement.height))
    }
}

/// Holds the height the popup measured, for `PopupFit` to fit the
/// window to. See the note on `MemoryPopupView.measurement`.
private final class PopupMeasurement: ObservableObject {
    @Published var height: CGFloat = 0
}

/// The height of the popup's own content, reported by the view that
/// draws it.
private struct PopupHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Fits the popup's window to the height the popup needs. SwiftUI
/// cannot shrink the window `MenuBarExtra` makes (an explicit frame
/// changes the view inside it, not the window), so the view asks
/// AppKit for the height and keeps the window's top edge, the one
/// under the menu bar, where it was.
private struct PopupFit: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> PopupFittingView { PopupFittingView() }

    func updateNSView(_ view: PopupFittingView, context: Context) {
        view.height = height
    }
}

/// The AppKit half of `PopupFit`: a view that knows the height to ask
/// for. It waits until SwiftUI has put it in the popup's window, then
/// asks once per new height.
private final class PopupFittingView: NSView {
    var height: CGFloat = 0 {
        didSet {
            guard height != oldValue else { return }
            fit()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fit()
    }

    private func fit() {
        guard height > 0 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window else { return }
            let frame = window.frame
            guard abs(frame.height - height) > 0.5 else { return }
            window.setFrame(
                NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height),
                display: true
            )
        }
    }
}
