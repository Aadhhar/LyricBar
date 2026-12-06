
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

    private let preferences =
        PreferencesManager.shared

    private var subscriptions = Set<AnyCancellable>()

    private var cursorAllowsVisibility = true

    private var overlaysVisible = false

    private var isEnabled = true

    private var screenWidth: CGFloat = 0

    // MARK: - Shared Rendering Clock

    private var renderTimer: Timer?

    private var currentFrameRate: Int?

    private var configuredFrameRate: Int {

        let rate = preferences.frameRate

        return [24, 30, 60].contains(rate)
            ? rate
            : 60
    }

    private var frameInterval: TimeInterval {

        1.0 / Double(configuredFrameRate)
    }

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

    // MARK: - Preferences

    private func observePreferences() {

        engine.applyPreferences(preferences)

        // Layout preferences.

        let layoutChanges = Publishers.MergeMany([

            preferences.$fontSize
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$wordScale
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$lineSpacing
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$wordSpacing
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher()
        ])

        layoutChanges

            .debounce(
                for: .milliseconds(150),
                scheduler: RunLoop.main
            )

            .sink { [weak self] _ in

                guard let self else {

                    return
                }

                self.engine.applyPreferences(
                    self.preferences
                )

                self.renderFrame()
            }

            .store(in: &subscriptions)

        // Visual preferences.

        let visualChanges = Publishers.MergeMany([

            preferences.$activeOpacity
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$inactiveOpacity
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$upcomingWordOpacity
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher(),

            preferences.$anchorPosition
                .removeDuplicates()
                .map { _ in () }
                .eraseToAnyPublisher()
        ])

        visualChanges

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateVisibility()
                self?.renderFrame()
            }

            .store(in: &subscriptions)

        // Hover behaviour.

        preferences.$hideOnHover

            .removeDuplicates()

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateVisibility()
            }

            .store(in: &subscriptions)

        // Rendering frequency.

        preferences.$frameRate

            .removeDuplicates()

            .receive(on: RunLoop.main)

            .sink { [weak self] _ in

                self?.updateRendering()
            }

            .store(in: &subscriptions)
    }

    // MARK: - Overlay Availability

    private var lyricsAvailable: Bool {

        playbackManager.playback != nil &&
        !lyricsManager.lines.isEmpty &&
        !preferences.lyricsFullyTransparent
    }

    // MARK: - Cursor Monitoring

    private func updateCursorMonitoring() {

        let shouldMonitor =

            isEnabled &&

            preferences.hideOnHover &&

            lyricsAvailable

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

        engine.update(
            lines: lyricsManager.lines
        )

        let position = max(
            0,
            song.estimatedPosition +
            lyricsManager.trackOffset
        )

        let adjustedDuration = max(
            0,
            song.duration +
            lyricsManager.trackOffset
        )

        let anchorPosition =
            CGFloat(preferences.anchorPosition)

        let scrollPosition = engine.scrollPosition(

            at: position,

            trackDuration: adjustedDuration,

            screenWidth: screenWidth,

            anchorPosition: anchorPosition
        )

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

                scrollPosition: scrollPosition,

                trackDuration: adjustedDuration,

                anchorPosition: anchorPosition
            )
        }
    }

    // MARK: - Rendering Lifecycle

    private func startRendering() {

        let frameRate = configuredFrameRate

        if renderTimer != nil,

           currentFrameRate == frameRate {

            return
        }

        stopRendering()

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

        currentFrameRate = frameRate
    }

    private func stopRendering() {

        renderTimer?.invalidate()

        renderTimer = nil

        currentFrameRate = nil
    }

    private func updateRendering() {

        let shouldAnimate =

            overlaysVisible &&

            playbackManager.playback?.state == .playing

        if shouldAnimate {

            startRendering()

        } else {

            stopRendering()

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

        screenWidth = screen.frame.width

        // Fit typography to the smaller
        // of the two overlay heights.

        engine.setAvailableHeight(

            min(
                leftArea.height,
                rightArea.height
            )
        )

        for area in [leftArea, rightArea] {

            createOverlay(

                frame: area,

                horizontalOffset:
                    area.minX - screen.frame.minX,

                screenWidth: screenWidth
            )
        }

        cursorMonitor.onVisibilityChanged = {
            [weak self] visible in

            guard let self else {

                return
            }

            self.cursorAllowsVisibility =

                self.preferences.hideOnHover

                ? visible

                : true

            self.updateVisibility()
        }

        observePreferences()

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

            (
                !preferences.hideOnHover ||

                cursorAllowsVisibility
            ) &&

            lyricsAvailable

        if shouldShow != overlaysVisible {

            overlaysVisible = shouldShow

            if shouldShow {

                renderFrame()
            }

            animateVisibility(
                visible: shouldShow
            )
        }

        updateRendering()
    }

    // MARK: - Visibility Animation

    private func animateVisibility(
        visible: Bool
    ) {

        let targetAlpha: CGFloat =
            visible ? 1 : 0

        let duration = min(
            max(preferences.fadeDuration, 0),
            0.5
        )

        NSAnimationContext.runAnimationGroup {

            context in

            context.duration = duration

            context.timingFunction =
                CAMediaTimingFunction(
                    name: .easeInEaseOut
                )

            for window in windows {

                window.animator().alphaValue =
                    targetAlpha
                }
            }
        }
}
