import SwiftUI
import AppKit

// Keep ratings available when the video player or another browsing control has focus.
// A local monitor only handles this app's window, never typing or modal dialogs.
struct RatingKeyboardShortcuts: NSViewRepresentable {
    var handle: (String) -> Bool

    func makeNSView(context: Context) -> ShortcutView {
        let view = ShortcutView()
        view.handle = handle
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: ShortcutView, context: Context) { view.handle = handle }
    static func dismantleNSView(_ view: ShortcutView, coordinator: ()) { view.stopMonitoring() }

    final class ShortcutView: NSView {
        var handle: ((String) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
                      !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField),
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                      let character = event.characters, ["0", "1", "2", "3", "4", "5", "9"].contains(character),
                      self.handle?(character) == true else { return event }
                return nil
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
