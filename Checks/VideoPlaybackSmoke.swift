import AppKit
import SwiftUI
import AVKit

// This must render a real player view: metadata/thumbnail checks do not instantiate
// _AVKit_SwiftUI's AVPlayerView subclass and cannot detect a missing AVKit dependency.
@main struct VideoPlaybackSmoke {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            for _ in 0..<3 {
                let player = AVPlayer()
                let host = NSHostingView(rootView: VideoPlayer(player: player))
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.orderFront(nil)
                host.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(300))
                player.pause()
                window.contentView = nil
                window.close()
            }
            print("PASS: video player view opens and closes repeatedly without a superclass-metadata crash")
            app.terminate(nil)
        }
        app.run()
    }
}
