//
//  StatusBarController.swift
//  MyApp
//
//  Created by Aadhhar on 07/12/26.
//



import AppKit

@MainActor
final class StatusBarController: NSObject {

    private var statusItem: NSStatusItem?
    private var visibilityItem: NSMenuItem?

    private let playbackManager: PlaybackManager
    private let lyricsManager: LyricsManager
    private let overlayManager: OverlayManager

    private var lyricsEnabled = true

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

        // Show debugger

        let debugger = NSMenuItem(
            title: "Show Debugger",
            action: #selector(showDebugger),
            keyEquivalent: ""
        )

        debugger.target = self

        menu.addItem(debugger)

        // Toggle lyrics

        let visibility = NSMenuItem(
            title: "Enable Lyrics",
            action: #selector(toggleLyrics),
            keyEquivalent: ""
        )

        visibility.target = self
        visibility.state = .on

        visibilityItem = visibility

        menu.addItem(visibility)

        // Refresh lyrics

        let refresh = NSMenuItem(
            title: "Refresh Lyrics",
            action: #selector(refreshLyrics),
            keyEquivalent: ""
        )

        refresh.target = self

        menu.addItem(refresh)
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

    // MARK: - Actions

    @objc private func showDebugger() {

        NSApp.activate(ignoringOtherApps: true)

        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue == "LyricBarDebugger"
        }) {

            if window.isMiniaturized {
                window.deminiaturize(nil)
            }

            window.makeKeyAndOrderFront(nil)

        } else {

            NotificationCenter.default.post(
                name: .showLyricBarDebugger,
                object: nil
            )
        }
    }

    @objc private func toggleLyrics() {

        lyricsEnabled.toggle()

        visibilityItem?.state =
            lyricsEnabled ? .on : .off

        overlayManager.setEnabled(lyricsEnabled)
    }

    @objc private func refreshLyrics() {

        guard let song = playbackManager.playback else {
            return
        }

        lyricsManager.refreshLyrics(for: song)
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }
}

extension Notification.Name {

    static let showLyricBarDebugger =
        Notification.Name("showLyricBarDebugger")
}
