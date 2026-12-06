
import AppKit
import QuartzCore
import Combine

@MainActor
final class OverlayManager {

    private var windows: [NSWindow] = []

    private let displayManager = DisplayManager()
    private let cursorMonitor = CursorMonitor()
    private let engine = MarqueeEngine()

    private let playbackManager: PlaybackManager
    private let lyricsManager: LyricsManager

    private let preferences = PreferencesManager.shared

    private var subscriptions = Set<AnyCancellable>()

    private var displayConfiguration:
        DisplayManager.Configuration?

    private var cursorAllowsVisibility = true
    private var overlaysVisible = false
    private var isEnabled = true

    private var isInitialised = false
    private var isReconfiguring = false
    private var isSuspended = false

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

    // MARK: - System Lifecycle

    func suspend() {

        guard !isSuspended else {
            return
        }

        isSuspended = true

        stopRendering()

        cursorMonitor.stop()

        cursorAllowsVisibility = true

        overlaysVisible = false

        NSAnimationContext.runAnimationGroup {

            context in

            context.duration = 0

            for window in windows {

                window.animator().alphaValue = 0
            }
        }
    }

    func resume() {

        guard isSuspended else {
            return
        }

        isSuspended = false

        refreshDisplayConfiguration(force: true)
    }

    func shutdown() {

        isSuspended = true

        isInitialised = false

        stopRendering()

        cursorMonitor.stop()

        cursorMonitor.onVisibilityChanged = nil

        subscriptions.removeAll()

        overlaysVisible = false

        destroyOverlayWindows()

        displayConfiguration = nil
    }

    // MARK: - Preferences

    private func observePreferences() {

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

    // MARK: - Display Observation

    private func observeDisplayChanges() {

        NotificationCenter.default.publisher(

            for:
                NSApplication
                .didChangeScreenParametersNotification

        )

        .debounce(
            for: .milliseconds(300),
            scheduler: RunLoop.main
        )

        .sink { [weak self] _ in

            self?.refreshDisplayConfiguration()
        }

        .store(in: &subscriptions)
    }

    // MARK: - Display Configuration

    func refreshDisplayConfiguration(
        force: Bool = false
    ) {

        guard isInitialised,

              !isReconfiguring,

              !isSuspended

        else {
            return
        }

        let newConfiguration =
            displayManager.currentConfiguration()

        // Avoid unnecessary window reconstruction.

        if !force,

           displayConfiguration == newConfiguration {

            return
        }

        isReconfiguring = true

        // Suspend rendering before removing windows.

        stopRendering()

        cursorMonitor.stop()

        overlaysVisible = false

        cursorAllowsVisibility = true

        destroyOverlayWindows()

        displayConfiguration = newConfiguration

        // No display currently available.

        guard let configuration = newConfiguration else {

            isReconfiguring = false

            return
        }

        // Recalculate effective font size.

        engine.setAvailableHeight(
            configuration.overlayHeight
        )

        engine.applyPreferences(preferences)

        // Configure cursor monitoring for
        // the selected display.

        cursorMonitor.configure(
            for: configuration
        )

        // Reconstruct overlay windows.

        for frame in configuration.overlayFrames {

            createOverlay(

                frame: frame,

                horizontalOffset:
                    configuration.horizontalOffset(
                        for: frame
                    ),

                screenWidth:
                    configuration.screenWidth
            )
        }

        isReconfiguring = false

        updateVisibility()
    }

    // MARK: - Window Destruction

    private func destroyOverlayWindows() {

        for window in windows {

            window.orderOut(nil)

            window.contentView = nil

            window.close()
        }

        windows.removeAll()
    }

    // MARK: - Overlay Availability

    private var lyricsAvailable: Bool {

        displayConfiguration != nil &&

        !windows.isEmpty &&

        playbackManager.playback != nil &&

        !lyricsManager.lines.isEmpty &&

        !preferences.lyricsFullyTransparent
    }

    // MARK: - Cursor Monitoring

    private func updateCursorMonitoring() {

        let shouldMonitor =

            !isSuspended &&

            !isReconfiguring &&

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

        guard !isReconfiguring,

              !isSuspended,

              overlaysVisible,

              let configuration =
                displayConfiguration,

              let song =
                playbackManager.playback,

              !lyricsManager.lines.isEmpty

        else {

            return
        }

        // Update shared lyric geometry once.

        engine.update(
            lines: lyricsManager.lines
        )

        // Calculate a shared playback timestamp.

        let position = max(
            0,
            song.estimatedPosition +
            lyricsManager.trackOffset
        )

        // Apply the track timing offset to
        // the endpoint as well.

        let adjustedDuration = max(
            0,
            song.duration +
            lyricsManager.trackOffset
        )

        let anchorPosition =
            CGFloat(preferences.anchorPosition)

        // Calculate shared horizontal position.

        let scrollPosition = engine.scrollPosition(

            at: position,

            trackDuration: adjustedDuration,

            screenWidth: configuration.screenWidth,

            anchorPosition: anchorPosition
        )

        // Update all overlay windows in a single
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

                scrollPosition: scrollPosition,

                trackDuration: adjustedDuration,

                anchorPosition: anchorPosition
            )
        }
    }

    // MARK: - Rendering Lifecycle

    private func startRendering() {

        guard isInitialised,

              !isSuspended,

              !isReconfiguring,

              overlaysVisible

        else {
            return
        }

        let frameRate = configuredFrameRate

        // Preserve the existing timer when
        // the rendering frequency is unchanged.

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

            isInitialised &&

            !isSuspended &&

            !isReconfiguring &&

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

        guard !isInitialised else {

            return
        }

        isInitialised = true

        isSuspended = false

        // Cursor visibility changes.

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

        // Register subscriptions only once.

        observePreferences()

        observeDisplayChanges()

        observePlayback()

        // Initialise display geometry.

        refreshDisplayConfiguration(force: true)
    }

    // MARK: - Playback Observation

    private func observePlayback() {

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

        guard isInitialised,

              !isReconfiguring,

              !isSuspended

        else {

            return
        }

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

            // Prepare the correct frame before
            // revealing the windows.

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
