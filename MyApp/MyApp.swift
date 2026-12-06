
import SwiftUI
import AppKit
import Combine

@main
struct MyApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self)
    var appDelegate

    var body: some Scene {

        WindowGroup {

            ContentView()
                .environmentObject(
                    appDelegate.playbackManager
                )
                .environmentObject(
                    appDelegate.lyricsManager
                )
        }
    }
}

@MainActor
final class AppDelegate:
    NSObject, NSApplicationDelegate {

    let playbackManager = PlaybackManager()
    let lyricsManager = LyricsManager()

    private var overlayManager: OverlayManager?
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {

        NSApp.setActivationPolicy(.accessory)

        overlayManager = OverlayManager(
            playbackManager: playbackManager,
            lyricsManager: lyricsManager
        )

        playbackManager.$playback
            .sink { [weak self] song in
                self?.lyricsManager.update(for: song)
            }
            .store(in: &subscriptions)

        overlayManager?.showOverlays()

        playbackManager.start()
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        playbackManager.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        false
    }
}
