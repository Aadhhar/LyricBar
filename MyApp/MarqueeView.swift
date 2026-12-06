
import AppKit

@MainActor
final class MarqueeView: NSView {

    private let engine: MarqueeEngine
    private let playbackManager: PlaybackManager
    private let lyricsManager: LyricsManager

    private let horizontalOffset: CGFloat
    private let screenWidth: CGFloat

    private var timer: Timer?

    // MARK: - Appearance

    private let inactiveOpacity: CGFloat = 0.35
    private let activeOpacity: CGFloat = 1.0
    private let highlightDuration: TimeInterval = 0.25
    private let anchorPosition: CGFloat = 0.75

    // MARK: - Initialisation

    init(
        frame: NSRect,
        engine: MarqueeEngine,
        playbackManager: PlaybackManager,
        lyricsManager: LyricsManager,
        horizontalOffset: CGFloat,
        screenWidth: CGFloat
    ) {
        self.engine = engine
        self.playbackManager = playbackManager
        self.lyricsManager = lyricsManager
        self.horizontalOffset = horizontalOffset
        self.screenWidth = screenWidth

        super.init(frame: frame)

        let refreshTimer = Timer(
            timeInterval: 1.0 / 60.0,
            repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsDisplay = true
            }
        }

        RunLoop.main.add(
            refreshTimer,
            forMode: .common
        )

        timer = refreshTimer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Highlight Animation

    private func smoothstep(_ value: Double) -> Double {

        let t = min(max(value, 0), 1)

        return t * t * (3 - 2 * t)
    }

    private func highlightOpacity(
        for index: Int,
        at position: TimeInterval
    ) -> CGFloat {

        let segments = engine.segments

        let start = segments[index].line.timestamp

        let end = index + 1 < segments.count
            ? segments[index + 1].line.timestamp
            : (playbackManager.playback?.duration ?? start + 5)

        let duration = min(
            highlightDuration,
            max(0, end - start) / 2
        )

        guard duration > 0 else {
            return inactiveOpacity
        }

        let fadeIn = smoothstep(
            (position - start) / duration
        )

        let fadeOut = 1 - smoothstep(
            (position - end) / duration
        )

        let intensity = CGFloat(fadeIn * fadeOut)

        return inactiveOpacity +
            (activeOpacity - inactiveOpacity) * intensity
    }

    // MARK: - Rendering

    override func draw(_ dirtyRect: NSRect) {

        super.draw(dirtyRect)

        // Background
        NSColor.black.setFill()
        bounds.fill()

        // Verify playback and lyrics availability
        guard let song = playbackManager.playback,
              !lyricsManager.lines.isEmpty
        else {
            return
        }

        engine.update(lines: lyricsManager.lines)

        // Corrected playback position
        let position = max(
            0,
            song.estimatedPosition +
            lyricsManager.trackOffset
        )

        // Calculate horizontal scrolling position
        let scrollPosition = engine.scrollPosition(
            at: position
        )

        let anchor = screenWidth * anchorPosition

        let translation =
            anchor -
            scrollPosition -
            horizontalOffset

        // Render visible lyric segments
        for (index, segment) in
            engine.segments.enumerated() {

            let x = segment.x + translation

            // Skip segments outside the overlay
            guard x + segment.width >= 0,
                  x <= bounds.width
            else {
                continue
            }

            // Calculate animated brightness
            let opacity = highlightOpacity(
                for: index,
                at: position
            )

            let text = segment.line.text.isEmpty
                ? "♪"
                : segment.line.text

            let attributes: [
                NSAttributedString.Key: Any
            ] = [
                .font: engine.font,

                .foregroundColor: NSColor.white
                    .withAlphaComponent(opacity)
            ]

            let size = (text as NSString).size(
                withAttributes: attributes
            )

            let y = (bounds.height - size.height) / 2

            (text as NSString).draw(
                at: NSPoint(x: x, y: y),
                withAttributes: attributes
            )
        }
    }
}
