
import SwiftUI
import AppKit
import Combine
import Darwin

@main
struct MyApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self)
    var appDelegate

    var body: some Scene {

        Settings {
            EmptyView()
        }
    }
}

// MARK: - Single Instance Lock

@MainActor
final class SingleInstanceLock {

    private var fileDescriptor: Int32 = -1

    func acquire() -> Bool {

        guard fileDescriptor == -1 else {
            return true
        }

        let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        .appendingPathComponent("LyricBar")

        do {

            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )

        } catch {

            print(
                "Could not create lock directory:",
                error
            )

            return false
        }

        let lockPath = directory
            .appendingPathComponent("instance.lock")
            .path

        let descriptor = open(
            lockPath,
            O_CREAT | O_RDWR | O_CLOEXEC,
            mode_t(S_IRUSR | S_IWUSR)
        )

        guard descriptor >= 0 else {

            print("Could not open instance lock")

            return false
        }

        guard flock(
            descriptor,
            LOCK_EX | LOCK_NB
        ) == 0 else {

            close(descriptor)

            return false
        }

        fileDescriptor = descriptor

        return true
    }

    func release() {

        guard fileDescriptor >= 0 else {
            return
        }

        flock(fileDescriptor, LOCK_UN)

        close(fileDescriptor)

        fileDescriptor = -1
    }
}

// MARK: - Debugger Window Controller

@MainActor
final class DebuggerWindowController:
    NSObject, NSWindowDelegate {

    private let playbackManager: PlaybackManager

    private let lyricsManager: LyricsManager

    private var window: NSWindow?

    private var contentAttached = false

    init(
        playbackManager: PlaybackManager,
        lyricsManager: LyricsManager
    ) {

        self.playbackManager = playbackManager

        self.lyricsManager = lyricsManager

        super.init()
    }

    // MARK: - Window Creation

    private func createWindow() -> NSWindow {

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 500,
                height: 620
            ),
            styleMask: [
                .titled,
                .closable,
                .miniaturizable
            ],
            backing: .buffered,
            defer: false
        )

        window.title = "LyricBar"

        window.identifier =
            NSUserInterfaceItemIdentifier(
                "LyricBarDebugger"
            )

        window.isReleasedWhenClosed = false

        window.delegate = self

        window.center()

        return window
    }

    // MARK: - Content Lifecycle

    private func attachContent() {

        guard !contentAttached,
              let window
        else {
            return
        }

        let content = ContentView()

            .environmentObject(playbackManager)

            .environmentObject(lyricsManager)

        window.contentViewController =
            NSHostingController(rootView: content)

        contentAttached = true
    }

    private func detachContent() {

        guard contentAttached,
              let window
        else {
            return
        }

        window.contentViewController = nil

        window.contentView = NSView(
            frame: NSRect(
                origin: .zero,
                size: window.contentLayoutRect.size
            )
        )

        contentAttached = false
    }

    // MARK: - Show Window

    func show() {

        if window == nil {

            window = createWindow()
        }

        guard let window else {
            return
        }

        attachContent()

        NSApp.activate(ignoringOtherApps: true)

        if window.isMiniaturized {

            window.deminiaturize(nil)
        }

        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Window Delegate

    func windowWillClose(
        _ notification: Notification
    ) {

        detachContent()

        window = nil
    }

    func windowDidMiniaturize(
        _ notification: Notification
    ) {

        detachContent()
    }

    func windowDidDeminiaturize(
        _ notification: Notification
    ) {

        attachContent()
    }
}

// MARK: - Application Delegate

@MainActor
final class AppDelegate:
    NSObject, NSApplicationDelegate {

    let playbackManager = PlaybackManager()

    let lyricsManager = LyricsManager()

    private let preferences =
        PreferencesManager.shared

    private let instanceLock = SingleInstanceLock()

    private var overlayManager: OverlayManager?

    private var statusBarController: StatusBarController?

    private var debuggerController: DebuggerWindowController?

    private var preferencesController:
        PreferencesWindowController?

    private var lifecycleManager: LifecycleManager?

    private var subscriptions = Set<AnyCancellable>()

    private var ownsInstanceLock = false

    private let activationNotification =
        Notification.Name(
            "com.aadhhar.lyricbar.activateExisting"
        )

    // MARK: - Application Startup

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {

        NSApp.setActivationPolicy(.accessory)

        // Prevent duplicate instances.

        guard instanceLock.acquire() else {

            activateExistingInstance()

            NSApp.terminate(nil)

            return
        }

        ownsInstanceLock = true

        // Create shared overlay manager.

        let overlay = OverlayManager(
            playbackManager: playbackManager,
            lyricsManager: lyricsManager
        )

        overlayManager = overlay

        overlay.setEnabled(
            preferences.lyricsEnabled
        )

        // Playback-to-lyrics connection.

        playbackManager.$playback

            .sink { [weak self] song in

                self?.lyricsManager.update(
                    for: song
                )
            }

            .store(in: &subscriptions)

        // Create debugger controller.

        debuggerController =
            DebuggerWindowController(
                playbackManager: playbackManager,
                lyricsManager: lyricsManager
            )

        // Create preferences controller.

        preferencesController =
            PreferencesWindowController()

        // Create system lifecycle controller.

        lifecycleManager =
            LifecycleManager(
                playbackManager: playbackManager,
                overlayManager: overlay
            )

        // Register window notifications.

        observeWindowNotifications()

        // Initialise overlay windows.

        overlay.showOverlays()

        // Create status bar controls.

        statusBarController = StatusBarController(
            playbackManager: playbackManager,
            lyricsManager: lyricsManager,
            overlayManager: overlay
        )

        // Start system lifecycle monitoring.

        lifecycleManager?.start()

        // Start Spotify monitoring.

        playbackManager.start()

        // Respect startup preferences.

        if preferences.openDebuggerOnStartup {

            debuggerController?.show()
        }
    }

    // MARK: - Window Notifications

    private func observeWindowNotifications() {

        NotificationCenter.default.publisher(
            for: .showLyricBarDebugger
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] _ in

            self?.debuggerController?.show()
        }

        .store(in: &subscriptions)

        NotificationCenter.default.publisher(
            for: .showLyricBarSettings
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] _ in

            self?.preferencesController?.show()
        }

        .store(in: &subscriptions)

        // Duplicate-instance activation.

        DistributedNotificationCenter.default()

            .publisher(for: activationNotification)

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.debuggerController?.show()
            }

            .store(in: &subscriptions)
    }

    // MARK: - Duplicate Instance Handling

    private func activateExistingInstance() {

        let currentPID =
            ProcessInfo.processInfo.processIdentifier

        let bundleID =
            Bundle.main.bundleIdentifier
            ?? "com.aadhhar.lyricbar"

        let existingInstance =
            NSRunningApplication.runningApplications(
                withBundleIdentifier: bundleID
            )
            .first {

                $0.processIdentifier != currentPID &&
                !$0.isTerminated
            }

        existingInstance?.activate(
            options: [.activateAllWindows]
        )

        DistributedNotificationCenter.default()
            .postNotificationName(
                activationNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
    }

    // MARK: - Application Shutdown

    func applicationWillTerminate(
        _ notification: Notification
    ) {

        guard ownsInstanceLock else {
            return
        }

        // Cancel pending wake recovery.

        lifecycleManager?.stop()

        // Stop rendering and remove overlays.

        overlayManager?.shutdown()

        // Stop Spotify monitoring.

        playbackManager.stop()
        lyricsManager.shutdown()

        // Remove application subscriptions.

        subscriptions.removeAll()

        // Release retained controllers.

        lifecycleManager = nil

        statusBarController = nil

        overlayManager = nil

        debuggerController = nil

        preferencesController = nil

        // Release single-instance lock last.

        instanceLock.release()

        ownsInstanceLock = false
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {

        false
    }
}
