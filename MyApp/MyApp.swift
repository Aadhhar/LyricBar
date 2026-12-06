
import SwiftUI
import AppKit
import Combine

@main
struct MyApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self)
    var appDelegate

    var body: some Scene {

        Window("LyricBar", id: "debugger") {

            DebuggerWindowView()
                .environmentObject(
                    appDelegate.playbackManager
                )
                .environmentObject(
                    appDelegate.lyricsManager
                )
        }
    }
}

// MARK: - Debugger Window

struct DebuggerWindowView: View {

    @Environment(\.openWindow)
    private var openWindow

    var body: some View {

        ContentView()

            .background {
                WindowIdentifierView()
            }

            .onReceive(
                NotificationCenter.default.publisher(
                    for: .showLyricBarDebugger
                )
            ) { _ in

                openWindow(id: "debugger")
            }
    }
}

// MARK: - Window Identification

struct WindowIdentifierView: NSViewRepresentable {

    func makeNSView(context: Context) -> NSView {

        let view = NSView()

        DispatchQueue.main.async {

            view.window?.identifier =
                NSUserInterfaceItemIdentifier(
                    "LyricBarDebugger"
                )
        }

        return view
    }

    func updateNSView(
        _ nsView: NSView,
        context: Context
    ) {}
}

// MARK: - Application Delegate

@MainActor
final class AppDelegate:
    NSObject, NSApplicationDelegate {

    let playbackManager = PlaybackManager()
    let lyricsManager = LyricsManager()

    private var overlayManager: OverlayManager?
    private var statusBarController: StatusBarController?

    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {

        NSApp.setActivationPolicy(.accessory)

        let overlay = OverlayManager(
            playbackManager: playbackManager,
            lyricsManager: lyricsManager
        )

        overlayManager = overlay

        playbackManager.$playback
            .sink { [weak self] song in

                self?.lyricsManager.update(for: song)
            }
            .store(in: &subscriptions)

        overlay.showOverlays()

        statusBarController = StatusBarController(
            playbackManager: playbackManager,
            lyricsManager: lyricsManager,
            overlayManager: overlay
        )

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
