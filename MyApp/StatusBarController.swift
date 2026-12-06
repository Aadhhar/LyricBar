
import AppKit
import Combine

@MainActor
final class StatusBarController: NSObject {

    private var statusItem: NSStatusItem?

    private var visibilityItem: NSMenuItem?

    private let playbackManager: PlaybackManager

    private let lyricsManager: LyricsManager

    private let overlayManager: OverlayManager

    private let preferences =
        PreferencesManager.shared

    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Initialisation

    init(
        playbackManager: PlaybackManager,
        lyricsManager: LyricsManager,
        overlayManager: OverlayManager
    ) {

        self.playbackManager = playbackManager

        self.lyricsManager = lyricsManager

        self.overlayManager = overlayManager

        super.init()

        setupStatusItem()

        observePreferences()
    }

    // MARK: - Status Item

    private func setupStatusItem() {

        let item = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )

        statusItem = item

        if let button = item.button {

            let image = NSImage(
                systemSymbolName: "waveform",
                accessibilityDescription: "LyricBar"
            )

            image?.isTemplate = true

            button.image = image

            button.toolTip = "LyricBar"
        }

        let menu = NSMenu()

        // Application name

        let title = NSMenuItem(
            title: "LyricBar",
            action: nil,
            keyEquivalent: ""
        )

        menu.addItem(title)

        menu.addItem(.separator())

        // Enable / Disable Lyrics

        let visibility = NSMenuItem(
            title: "Enable Lyrics",
            action: #selector(toggleLyrics),
            keyEquivalent: ""
        )

        visibility.target = self

        visibility.state =
            preferences.lyricsEnabled ? .on : .off

        visibilityItem = visibility

        menu.addItem(visibility)

        // Refresh Lyrics

        let refresh = NSMenuItem(
            title: "Refresh Lyrics",
            action: #selector(refreshLyrics),
            keyEquivalent: ""
        )

        refresh.target = self

        menu.addItem(refresh)

        menu.addItem(.separator())

        // Settings

        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )

        settings.target = self

        settings.keyEquivalentModifierMask = [.command]

        menu.addItem(settings)

        // Debugger

        let debugger = NSMenuItem(
            title: "Show Debugger",
            action: #selector(showDebugger),
            keyEquivalent: ""
        )

        debugger.target = self

        menu.addItem(debugger)

        menu.addItem(.separator())

        // Quit

        let quit = NSMenuItem(
            title: "Quit LyricBar",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )

        quit.target = self

        menu.addItem(quit)

        item.menu = menu
    }

    // MARK: - Preferences Observation

    private func observePreferences() {

        preferences.$lyricsEnabled

            .removeDuplicates()

            .receive(on: RunLoop.main)

            .sink { [weak self] enabled in

                guard let self else {
                    return
                }

                self.visibilityItem?.state =
                    enabled ? .on : .off

                self.overlayManager.setEnabled(
                    enabled
                )
            }

            .store(in: &subscriptions)
    }

    // MARK: - Actions

    @objc private func showSettings() {

        NotificationCenter.default.post(
            name: .showLyricBarSettings,
            object: nil
        )
    }

    @objc private func showDebugger() {

        NotificationCenter.default.post(
            name: .showLyricBarDebugger,
            object: nil
        )
    }

    @objc private func toggleLyrics() {

        preferences.lyricsEnabled.toggle()
    }

    @objc private func refreshLyrics() {

        guard let song = playbackManager.playback
        else {
            return
        }

        lyricsManager.refreshLyrics(for: song)
    }

    @objc private func quitApplication() {

        NSApp.terminate(nil)
    }
}

// MARK: - Application Notifications

extension Notification.Name {

    static let showLyricBarDebugger =
        Notification.Name(
            "showLyricBarDebugger"
        )

    static let showLyricBarSettings =
        Notification.Name(
            "showLyricBarSettings"
        )
}
