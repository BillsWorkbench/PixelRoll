import AppKit
import SwiftUI

enum AppAppearance: String {
    case light = "Light"
    case dark = "Dark"

    var opposite: Self { self == .light ? .dark : .light }
    var symbol: String { self == .light ? "sun.max" : "moon" }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
    var nativeAppearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

@main
struct FStopApp: App {
    init() { NetworkScanHelper.runIfRequested() }
    var body: some Scene {
        WindowGroup("fStop") {
            FStopWindow()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 680)
    }
}

private struct FStopWindow: View {
    @AppStorage("fStop.appearance") private var appearance: AppAppearance = .light

    var body: some View {
        ContentView(appearance: $appearance)
            .preferredColorScheme(appearance.colorScheme)
            .background(WindowAppearance(appearance: appearance))
    }
}

private struct WindowAppearance: NSViewRepresentable {
    let appearance: AppAppearance

    func makeNSView(context: Context) -> AppearanceView {
        AppearanceView()
    }

    func updateNSView(_ view: AppearanceView, context: Context) {
        view.selectedAppearance = appearance
        view.applyAppearance()
    }

    final class AppearanceView: NSView {
        var selectedAppearance: AppAppearance = .light

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyAppearance()
        }

        func applyAppearance() {
            window?.appearance = selectedAppearance.nativeAppearance
        }
    }
}
