import AppKit
import KEHPCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide Dock icon even when launched via `swift run` outside a `.app` bundle.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct KEHPApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var radio = RadioController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(radio: radio)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarIconName)
                if radio.isRadioActive, !radio.isPausedByUser, let current = radio.nowPlaying {
                    Text(shortMenuTitle(for: current))
                        .lineLimit(1)
                } else {
                    Text("KE-HP")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIconName: String {
        if !radio.isRadioActive {
            return "antenna.radiowaves.left.and.right"
        }
        if radio.isPausedByUser {
            return "pause.circle"
        }
        return "dot.radiowaves.left.and.right"
    }

    private func shortMenuTitle(for item: QueuedTrack) -> String {
        let title = item.appleTrack.trackName
        if title.count <= 18 {
            return title
        }
        return String(title.prefix(17)) + "…"
    }
}
