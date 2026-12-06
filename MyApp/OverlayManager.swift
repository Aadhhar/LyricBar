
import AppKit
import QuartzCore
import Combine

@MainActor
final class OverlayManager {

    private var windows: [NSWindow] = []

    private let cursorMonitor = CursorMonitor()
    private let engine = MarqueeEngine()

    private let playbackManager: PlaybackManager
    private let lyricsManager: LyricsManager

    private var subscriptions = Set<AnyCancellable>()

    private var cursorAllowsVisibility = true
    private var overlaysVisible = false
    private var isEnabled = true

    init(
        playbackManager: PlaybackManager,
        lyricsManager: LyricsManager
    ) {
        self.playbackManager = playbackManager
        self.lyricsManager = lyricsManager
    }

    
    func setEnabled(_ enabled: Bool) {

        isEnabled = enabled

        updateVisibility()
    }
    
    func showOverlays() {

        guard let screen = NSScreen.main,
              let leftArea = screen.auxiliaryTopLeftArea,
              let rightArea = screen.auxiliaryTopRightArea
        else {
            return
        }

        for area in [leftArea, rightArea] {

            createOverlay(
                frame: area,
                horizontalOffset:
                    area.minX - screen.frame.minX,
                screenWidth: screen.frame.width
            )
        }

        cursorMonitor.onVisibilityChanged = {
            [weak self] visible in

            self?.cursorAllowsVisibility = visible
            self?.updateVisibility()
        }

        cursorMonitor.start()

        playbackManager.$playback
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &subscriptions)

        lyricsManager.$lines
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &subscriptions)

        updateVisibility()
    }

    private func createOverlay(
        frame: NSRect,
        horizontalOffset: CGFloat,
        screenWidth: CGFloat
    ) {

        let window = NSPanel(
            contentRect: frame,
            styleMask: [
                .borderless,
                .nonactivatingPanel
            ],
            backing: .buffered,
            defer: false
        )

        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true

        window.level = .statusBar + 1
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isMovable = false
        window.isReleasedWhenClosed = false

        window.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        window.contentView = MarqueeView(
            frame: NSRect(
                origin: .zero,
                size: frame.size
            ),
            engine: engine,
            playbackManager: playbackManager,
            lyricsManager: lyricsManager,
            horizontalOffset: horizontalOffset,
            screenWidth: screenWidth
        )

        window.alphaValue = 0
        window.orderFrontRegardless()

        windows.append(window)
    }

    private func updateVisibility() {

        let hasPlayback =
            playbackManager.playback != nil

        let hasLyrics =
            !lyricsManager.lines.isEmpty

        let shouldShow =
            isEnabled &&
            cursorAllowsVisibility &&
            hasPlayback &&
            hasLyrics

        guard shouldShow != overlaysVisible else {
            return
        }

        overlaysVisible = shouldShow

        NSAnimationContext.runAnimationGroup {
            context in

            context.duration = 0.15

            context.timingFunction =
                CAMediaTimingFunction(
                    name: .easeInEaseOut
                )

            for window in windows {
                window.animator().alphaValue =
                    shouldShow ? 1 : 0
            }
        }
    }
}
