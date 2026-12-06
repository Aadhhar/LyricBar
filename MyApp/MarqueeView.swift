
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
    private let upcomingWordOpacity: CGFloat = 0.50
    private let activeOpacity: CGFloat = 1.0

    private let highlightDuration: TimeInterval = 0.25
    private let wordScaleIn: TimeInterval = 0.18
    private let wordScaleOut: TimeInterval = 0.22

    private let anchorPosition: CGFloat = 0.85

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

    // MARK: - Easing

    private func smoothstep(
        _ value: Double
    ) -> Double {

        let t = min(max(value, 0), 1)

        return t * t * (3 - 2 * t)
    }

    // MARK: - Line Highlighting

    private func highlightOpacity(
        for index: Int,
        at position: TimeInterval
    ) -> CGFloat {

        let segments = engine.segments

        let start = segments[index].line.timestamp

        let end = index + 1 < segments.count
            ? segments[index + 1].line.timestamp
            : (playbackManager.playback?.duration
               ?? start + 5)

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

        return inactiveOpacity +
            (activeOpacity - inactiveOpacity) *
            CGFloat(fadeIn * fadeOut)
    }

    // MARK: - Word Animation

    private func scale(
        for word: LyricsWord,
        at position: TimeInterval
    ) -> CGFloat {

        let duration = max(
            0.001,
            word.endTime - word.startTime
        )

        let riseDuration = min(
            wordScaleIn,
            duration / 2
        )

        let rise = smoothstep(
            (position - word.startTime)
            / riseDuration
        )

        let fall = 1 - smoothstep(
            (position - word.endTime)
            / wordScaleOut
        )

        let intensity = CGFloat(rise * fall)

        return 1 +
            (engine.wordScale - 1) * intensity
    }

    private func wordOpacity(
        for word: LyricsWord,
        lineOpacity: CGFloat,
        at position: TimeInterval
    ) -> CGFloat {

        let progress = smoothstep(
            (position - word.startTime) / 0.15
        )

        let brightness =
            upcomingWordOpacity +
            (activeOpacity - upcomingWordOpacity) *
            CGFloat(progress)

        let lineIntensity =
            (lineOpacity - inactiveOpacity) /
            (activeOpacity - inactiveOpacity)

        return inactiveOpacity +
            (brightness - inactiveOpacity) *
            lineIntensity
    }

    // MARK: - Rendering

    override func draw(_ dirtyRect: NSRect) {

        super.draw(dirtyRect)

        NSColor.black.setFill()
        bounds.fill()

        guard let song = playbackManager.playback,
              !lyricsManager.lines.isEmpty
        else {
            return
        }

        engine.update(lines: lyricsManager.lines)

        let position = max(
            0,
            song.estimatedPosition +
            lyricsManager.trackOffset
        )

        let scrollPosition = engine.scrollPosition(
            at: position
        )

        let anchor = screenWidth * anchorPosition

        let translation =
            anchor -
            scrollPosition -
            horizontalOffset

        for (index, segment) in
            engine.segments.enumerated() {

            let x = segment.x + translation

            guard x + segment.width >= 0,
                  x <= bounds.width
            else {
                continue
            }

            let opacity = highlightOpacity(
                for: index,
                at: position
            )

            if !segment.words.isEmpty {

                drawWords(
                    segment,
                    x: x,
                    lineOpacity: opacity,
                    position: position
                )

            } else {

                drawLine(
                    segment,
                    x: x,
                    opacity: opacity
                )
            }
        }
    }

    // MARK: - Word Rendering

    private func drawWords(
        _ segment: MarqueeEngine.Segment,
        x: CGFloat,
        lineOpacity: CGFloat,
        position: TimeInterval
    ) {

        for item in segment.words {

            let word = item.word

            let slotX = x + item.x

            guard slotX + item.reservedWidth >= 0,
                  slotX <= bounds.width
            else {
                continue
            }

            let scaleFactor = scale(
                for: word,
                at: position
            )

            let font = NSFont.systemFont(
                ofSize: engine.font.pointSize *
                    scaleFactor,
                weight: .medium
            )

            let opacity = wordOpacity(
                for: word,
                lineOpacity: lineOpacity,
                at: position
            )

            let text = word.text
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

            let attributes: [
                NSAttributedString.Key: Any
            ] = [
                .font: font,

                .foregroundColor: NSColor.white
                    .withAlphaComponent(opacity)
            ]

            let size = (text as NSString).size(
                withAttributes: attributes
            )

            // Centre the animated word in its fixed slot.

            let wordX = slotX +
                (item.reservedWidth - size.width) / 2

            let wordY =
                (bounds.height - size.height) / 2

            (text as NSString).draw(
                at: NSPoint(
                    x: wordX,
                    y: wordY
                ),
                withAttributes: attributes
            )
        }
    }

    // MARK: - Line-Sync Fallback

    private func drawLine(
        _ segment: MarqueeEngine.Segment,
        x: CGFloat,
        opacity: CGFloat
    ) {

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
