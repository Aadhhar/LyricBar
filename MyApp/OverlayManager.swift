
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

    private var screenWidth: CGFloat = 0

    // MARK: - Shared Rendering Clock

    private var renderTimer: Timer?

    private let frameInterval: TimeInterval =
        1.0 / 60.0

    // MARK: - Initialisation

    init(
        playbackManager: PlaybackManager,
        lyricsManager: LyricsManager
    ) {

        self.playbackManager = playbackManager

        self.lyricsManager = lyricsManager
    }

    // MARK: - Overlay Controls

    func setEnabled(_ enabled: Bool) {

        guard isEnabled != enabled else {
            return
        }

        isEnabled = enabled

        updateVisibility()
    }

    // MARK: - Cursor Monitoring

    private func updateCursorMonitoring() {

        let shouldMonitor =
            isEnabled &&
            playbackManager.playback != nil &&
            !lyricsManager.lines.isEmpty

        if shouldMonitor {

            cursorMonitor.start()

        } else {

            cursorMonitor.stop()

            cursorAllowsVisibility = true
        }
    }

    // MARK: - Shared Frame Rendering

    private func renderFrame() {

        guard overlaysVisible,

              let song = playbackManager.playback,

              !lyricsManager.lines.isEmpty

        else {

            return
        }

        // Update shared lyric geometry once.

        engine.update(
            lines: lyricsManager.lines
        )

        // Calculate one playback timestamp
        // for both overlay windows.

        let position = max(
            0,
            song.estimatedPosition +
            lyricsManager.trackOffset
        )

        // Apply the timing offset to the track
        // endpoint as well.

        let adjustedDuration = max(
            0,
            song.duration +
            lyricsManager.trackOffset
        )

        // Calculate the scrolling position,
        // including the final lyric exit.

        let scrollPosition = engine.scrollPosition(
            at: position,
            trackDuration: adjustedDuration,
            screenWidth: screenWidth
        )

        // Both overlays update in a single
        // Core Animation transaction.

        CATransaction.begin()

        CATransaction.setDisableActions(true)

        defer {

            CATransaction.commit()
        }

        for window in windows {

            guard let view =
                window.contentView as? MarqueeView
            else {

                continue
            }

            view.renderFrame(
                position: position,
                scrollPosition: scrollPosition
            )
        }
    }

    // MARK: - Rendering Lifecycle

    private func startRendering() {

        guard renderTimer == nil else {

            return
        }

        // Render immediately instead of waiting
        // for the first scheduled timer callback.

        renderFrame()

        let timer = Timer(
            timeInterval: frameInterval,
            repeats: true
        ) { [weak self] timer in

            MainActor.assumeIsolated {

                guard let self else {

                    timer.invalidate()

                    return
                }

                self.renderFrame()
            }
        }

        RunLoop.main.add(
            timer,
            forMode: .common
        )

        renderTimer = timer
    }

    private func stopRendering() {

        renderTimer?.invalidate()

        renderTimer = nil
    }

    private func updateRendering() {

        let shouldAnimate =
            overlaysVisible &&
            playbackManager.playback?.state == .playing

        if shouldAnimate {

            startRendering()

        } else {

            stopRendering()

            // When paused, update the frame only
            // in response to playback or offset changes.

            if overlaysVisible {

                renderFrame()
            }
        }
    }

    // MARK: - Overlay Setup

    func showOverlays() {

        guard windows.isEmpty else {

            return
        }

        guard let screen = NSScreen.main,

              let leftArea =
                screen.auxiliaryTopLeftArea,

              let rightArea =
                screen.auxiliaryTopRightArea

        else {

            return
        }

        // Cache the screen width so it does not
        // need to be retrieved every frame.

        screenWidth = screen.frame.width

        for area in [leftArea, rightArea] {

            createOverlay(
                frame: area,

                horizontalOffset:
                    area.minX - screen.frame.minX,

                screenWidth: screenWidth
            )
        }

        // Cursor visibility changes.

        cursorMonitor.onVisibilityChanged = {
            [weak self] visible in

            self?.cursorAllowsVisibility = visible

            self?.updateVisibility()
        }

        // Playback updates.

        playbackManager.$playback

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateVisibility()
            }

            .store(in: &subscriptions)

        // Lyrics updates.

        lyricsManager.$lines

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateVisibility()
            }

            .store(in: &subscriptions)

        // Timing offset updates.

        lyricsManager.$trackOffset

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateRendering()
            }

            .store(in: &subscriptions)

        updateVisibility()
    }

    // MARK: - Window Creation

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

    // MARK: - Visibility

    private func updateVisibility() {

        updateCursorMonitoring()

        let shouldShow =
            isEnabled &&
            cursorAllowsVisibility &&
            playbackManager.playback != nil &&
            !lyricsManager.lines.isEmpty

        if shouldShow != overlaysVisible {

            overlaysVisible = shouldShow

            // Prepare the correct current frame
            // before fading the overlays in.

            if shouldShow {

                renderFrame()
            }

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

        updateRendering()
    }
}
