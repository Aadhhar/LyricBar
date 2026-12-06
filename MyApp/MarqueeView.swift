
import AppKit
import QuartzCore

@MainActor
final class MarqueeView: NSView {

    private let engine: MarqueeEngine
    private let playbackManager: PlaybackManager
    private let lyricsManager: LyricsManager

    private let horizontalOffset: CGFloat
    private let screenWidth: CGFloat

    // MARK: - Appearance

    private let inactiveOpacity: CGFloat = 0.35
    private let upcomingWordOpacity: CGFloat = 0.50
    private let activeOpacity: CGFloat = 1.0

    private let highlightDuration: TimeInterval = 0.25
    private let wordScaleIn: TimeInterval = 0.18
    private let wordScaleOut: TimeInterval = 0.22

    private let anchorPosition: CGFloat = 0.85

    // MARK: - Layer Models

    private struct WordLayer {

        let segment: MarqueeEngine.WordSegment

        let layer: CALayer
    }

    private struct SegmentLayer {

        let segment: MarqueeEngine.Segment

        let container: CALayer

        let textLayer: CALayer?

        let wordLayers: [WordLayer]
    }

    // MARK: - Rendering State

    private let marqueeLayer = CALayer()

    private var segmentLayers: [SegmentLayer] = []

    private var renderedRevision = -1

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

        setupLayers()
    }

    required init?(coder: NSCoder) {

        fatalError("init(coder:) is not supported")
    }

    // MARK: - Layer Setup

    private func setupLayers() {

        wantsLayer = true

        layer?.backgroundColor = NSColor.black.cgColor

        layer?.masksToBounds = true

        marqueeLayer.anchorPoint = .zero

        marqueeLayer.position = .zero

        marqueeLayer.bounds = CGRect(
            origin: .zero,
            size: bounds.size
        )

        marqueeLayer.masksToBounds = false

        layer?.addSublayer(marqueeLayer)
    }

    // MARK: - Text Layers

    private func createTextLayer(
        image: CGImage?,
        size: CGSize
    ) -> CALayer {

        let textLayer = CALayer()

        textLayer.contents = image

        textLayer.bounds = CGRect(
            origin: .zero,
            size: size
        )

        textLayer.contentsGravity = .resize

        textLayer.contentsScale = 3

        textLayer.magnificationFilter = .linear

        textLayer.minificationFilter = .linear

        textLayer.anchorPoint = CGPoint(
            x: 0.5,
            y: 0.5
        )

        textLayer.opacity = Float(inactiveOpacity)

        return textLayer
    }

    // MARK: - Rebuild Layer Hierarchy

    private func rebuildLayers() {

        marqueeLayer.sublayers?.forEach {

            $0.removeFromSuperlayer()
        }

        segmentLayers.removeAll()

        for segment in engine.segments {

            let container = CALayer()

            container.anchorPoint = .zero

            container.position = CGPoint(
                x: segment.x,
                y: 0
            )

            container.bounds = CGRect(
                x: 0,
                y: 0,
                width: segment.width,
                height: bounds.height
            )

            var words: [WordLayer] = []

            var lineLayer: CALayer?

            if !segment.words.isEmpty {

                for item in segment.words {

                    let wordLayer = createTextLayer(
                        image: item.image,
                        size: item.imageSize
                    )

                    wordLayer.position = CGPoint(
                        x: item.x +
                            item.reservedWidth / 2,

                        y: bounds.height / 2
                    )

                    container.addSublayer(wordLayer)

                    words.append(
                        WordLayer(
                            segment: item,
                            layer: wordLayer
                        )
                    )
                }

            } else {

                let textLayer = createTextLayer(
                    image: segment.image,
                    size: segment.imageSize
                )

                textLayer.position = CGPoint(
                    x: segment.imageSize.width / 2,
                    y: bounds.height / 2
                )

                container.addSublayer(textLayer)

                lineLayer = textLayer
            }

            container.isHidden = true

            marqueeLayer.addSublayer(container)

            segmentLayers.append(

                SegmentLayer(
                    segment: segment,
                    container: container,
                    textLayer: lineLayer,
                    wordLayers: words
                )
            )
        }

        renderedRevision = engine.revision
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

    // MARK: - Frame Rendering

    // Called by the shared rendering clock
    // owned by OverlayManager.

    func renderFrame(
        position: TimeInterval,
        scrollPosition: CGFloat
    ) {

        guard playbackManager.playback != nil,
              !lyricsManager.lines.isEmpty
        else {

            marqueeLayer.isHidden = true

            return
        }

        marqueeLayer.isHidden = false

        if renderedRevision != engine.revision {

            rebuildLayers()
        }

        let anchor = screenWidth * anchorPosition

        let translation =
            anchor -
            scrollPosition -
            horizontalOffset

        // Move the complete lyric strip.

        let newPosition = CGPoint(
            x: translation,
            y: 0
        )

        if marqueeLayer.position != newPosition {

            marqueeLayer.position = newPosition
        }

        // Update visible lyric segments.

        for (index, item) in
            segmentLayers.enumerated() {

            let segment = item.segment

            let x = segment.x + translation

            let isVisible =
                x + segment.width >= 0 &&
                x <= bounds.width

            if item.container.isHidden == isVisible {

                item.container.isHidden = !isVisible
            }

            guard isVisible else {
                continue
            }

            let lineOpacity = highlightOpacity(
                for: index,
                at: position
            )

            // Line-synchronised lyrics.

            if let textLayer = item.textLayer {

                let opacity = Float(lineOpacity)

                if textLayer.opacity != opacity {

                    textLayer.opacity = opacity
                }
            }

            // Word-synchronised lyrics.

            for wordItem in item.wordLayers {

                let word = wordItem.segment.word

                let slotX =
                    x + wordItem.segment.x

                let wordVisible =
                    slotX +
                    wordItem.segment.reservedWidth >= 0 &&
                    slotX <= bounds.width

                if wordItem.layer.isHidden == wordVisible {

                    wordItem.layer.isHidden = !wordVisible
                }

                guard wordVisible else {
                    continue
                }

                let scaleFactor = scale(
                    for: word,
                    at: position
                )

                let opacity = Float(

                    wordOpacity(
                        for: word,
                        lineOpacity: lineOpacity,
                        at: position
                    )
                )

                let transform =
                    CATransform3DMakeScale(
                        scaleFactor,
                        scaleFactor,
                        1
                    )

                if !CATransform3DEqualToTransform(
                    wordItem.layer.transform,
                    transform
                ) {

                    wordItem.layer.transform = transform
                }

                if wordItem.layer.opacity != opacity {

                    wordItem.layer.opacity = opacity
                }
            }
        }
    }
}
