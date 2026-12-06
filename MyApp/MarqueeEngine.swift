
import AppKit
import QuartzCore

@MainActor
final class MarqueeEngine {

    // MARK: - Layout Models

    struct WordSegment {

        let word: LyricsWord

        let x: CGFloat
        let width: CGFloat
        let reservedWidth: CGFloat

        let image: CGImage?
        let imageSize: CGSize
    }

    struct Segment {

        let line: LyricsLine

        let x: CGFloat
        let width: CGFloat

        let words: [WordSegment]

        let image: CGImage?
        let imageSize: CGSize

        var center: CGFloat {
            x + width / 2
        }
    }

    private struct TextBitmap {

        let image: CGImage?
        let size: CGSize
    }

    private struct LayoutConfiguration: Equatable {

        let fontSize: CGFloat

        let wordScale: CGFloat

        let lineSpacing: CGFloat

        let wordSpacing: CGFloat
    }

    // MARK: - Appearance

    private(set) var font = NSFont.systemFont(
        ofSize: 16,
        weight: .medium
    )

    private(set) var spacing: CGFloat = 65

    private(set) var wordSpacing: CGFloat = 4

    private(set) var wordScale: CGFloat = 1.2

    private let bitmapScale: CGFloat = 3

    private var availableHeight: CGFloat = 38

    private var configuration = LayoutConfiguration(
        fontSize: 16,
        wordScale: 1.2,
        lineSpacing: 65,
        wordSpacing: 4
    )

    // MARK: - State

    private(set) var segments: [Segment] = []

    private(set) var revision: Int = 0

    private var previousLines: [LyricsLine] = []

    private var bitmapCache: [String: TextBitmap] = [:]

    private var layoutInvalidated = true

    // MARK: - Typography Fitting

    static func fittedFontSize(
        requestedSize: CGFloat,
        wordScale: CGFloat,
        availableHeight: CGFloat
    ) -> CGFloat {

        let usableHeight = max(
            1,
            availableHeight - 4
        )

        let scale = max(1, wordScale)

        func fits(_ size: CGFloat) -> Bool {

            let font = NSFont.systemFont(
                ofSize: size,
                weight: .medium
            )

            let measuredHeight = (
                "AgjyÉ" as NSString
            ).size(
                withAttributes: [.font: font]
            ).height

            let metricHeight =
                font.ascender -
                font.descender +
                font.leading

            let height = max(
                measuredHeight,
                metricHeight
            )

            return height * scale <= usableHeight
        }

        if fits(requestedSize) {

            return requestedSize
        }

        // Find the largest font size that fits.

        var low: CGFloat = 1

        var high = requestedSize

        for _ in 0..<16 {

            let middle = (low + high) / 2

            if fits(middle) {

                low = middle

            } else {

                high = middle
            }
        }

        // Round down to a tenth of a point.

        return max(
            1,
            floor(low * 10) / 10
        )
    }

    func setAvailableHeight(
        _ height: CGFloat
    ) {

        availableHeight = max(1, height)
    }

    // MARK: - Preferences

    func applyPreferences(
        _ preferences: PreferencesManager
    ) {

        let effectiveFontSize = Self.fittedFontSize(

            requestedSize:
                CGFloat(preferences.fontSize),

            wordScale:
                CGFloat(preferences.wordScale),

            availableHeight:
                availableHeight
        )

        let newConfiguration = LayoutConfiguration(

            fontSize: effectiveFontSize,

            wordScale:
                CGFloat(preferences.wordScale),

            lineSpacing:
                CGFloat(preferences.lineSpacing),

            wordSpacing:
                CGFloat(preferences.wordSpacing)
        )

        guard configuration != newConfiguration else {

            return
        }

        // Regenerate bitmaps only when the
        // effective font size changes.

        if configuration.fontSize !=
            newConfiguration.fontSize {

            font = NSFont.systemFont(

                ofSize: newConfiguration.fontSize,

                weight: .medium
            )

            bitmapCache.removeAll()
        }

        spacing = newConfiguration.lineSpacing

        wordSpacing = newConfiguration.wordSpacing

        wordScale = newConfiguration.wordScale

        configuration = newConfiguration

        layoutInvalidated = true
    }

    // MARK: - Layout

    func update(lines: [LyricsLine]) {

        let lyricsChanged = lines != previousLines

        guard lyricsChanged || layoutInvalidated else {

            return
        }

        if lyricsChanged {

            bitmapCache.removeAll()
        }

        previousLines = lines

        segments.removeAll()

        var x: CGFloat = 0

        for line in lines {

            var wordSegments: [WordSegment] = []

            var lineWidth: CGFloat = 0

            var lineImage: CGImage?

            var lineImageSize: CGSize = .zero

            if let words = line.words,
               !words.isEmpty {

                var wordX: CGFloat = 0

                for word in words {

                    let text = word.text
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines
                        )

                    let bitmap = renderText(text)

                    let width = bitmap.size.width

                    let reservedWidth =
                        width * wordScale

                    wordSegments.append(

                        WordSegment(
                            word: word,
                            x: wordX,
                            width: width,
                            reservedWidth: reservedWidth,
                            image: bitmap.image,
                            imageSize: bitmap.size
                        )
                    )

                    wordX += reservedWidth + wordSpacing
                }

                lineWidth = max(
                    0,
                    wordX - wordSpacing
                )

            } else {

                let text = line.text.isEmpty
                    ? "♪"
                    : line.text

                let bitmap = renderText(text)

                lineWidth = bitmap.size.width

                lineImage = bitmap.image

                lineImageSize = bitmap.size
            }

            segments.append(

                Segment(
                    line: line,
                    x: x,
                    width: lineWidth,
                    words: wordSegments,
                    image: lineImage,
                    imageSize: lineImageSize
                )
            )

            x += lineWidth + spacing
        }

        layoutInvalidated = false

        revision += 1
    }

    // MARK: - Bitmap Cache

    private func renderText(
        _ text: String
    ) -> TextBitmap {

        if let cached = bitmapCache[text] {

            return cached
        }

        let attributes: [
            NSAttributedString.Key: Any
        ] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]

        let measuredSize = (text as NSString).size(
            withAttributes: attributes
        )

        let width = max(
            1,
            Int(ceil(measuredSize.width * bitmapScale))
        )

        let height = max(
            1,
            Int(ceil(measuredSize.height * bitmapScale))
        )

        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(

            data: nil,

            width: width,

            height: height,

            bitsPerComponent: 8,

            bytesPerRow: 0,

            space: colorSpace,

            bitmapInfo:
                CGImageAlphaInfo.premultipliedLast.rawValue

        ) else {

            return TextBitmap(
                image: nil,
                size: measuredSize
            )
        }

        context.scaleBy(
            x: bitmapScale,
            y: bitmapScale
        )

        context.setAllowsAntialiasing(true)

        context.setShouldAntialias(true)

        NSGraphicsContext.saveGraphicsState()

        NSGraphicsContext.current = NSGraphicsContext(
            cgContext: context,
            flipped: false
        )

        (text as NSString).draw(
            at: .zero,
            withAttributes: attributes
        )

        NSGraphicsContext.restoreGraphicsState()

        let bitmap = TextBitmap(

            image: context.makeImage(),

            size: measuredSize
        )

        bitmapCache[text] = bitmap

        return bitmap
    }

    // MARK: - Playback

    func activeIndex(
        at position: TimeInterval
    ) -> Int? {

        var low = 0

        var high = segments.count

        while low < high {

            let mid = low + (high - low) / 2

            if segments[mid].line.timestamp <= position {

                low = mid + 1

            } else {

                high = mid
            }
        }

        return low > 0 ? low - 1 : nil
    }

    // MARK: - Scroll Position

    func scrollPosition(
        at position: TimeInterval,
        trackDuration: TimeInterval,
        screenWidth: CGFloat,
        anchorPosition: CGFloat
    ) -> CGFloat {

        guard let first = segments.first else {

            return 0
        }

        guard let index = activeIndex(
            at: position
        ) else {

            return first.center
        }

        let current = segments[index]

        // Final lyric exit.

        guard index + 1 < segments.count else {

            let interval = max(
                0.001,
                trackDuration -
                current.line.timestamp
            )

            let progress = min(
                max(
                    (position - current.line.timestamp)
                    / interval,
                    0
                ),
                1
            )

            let anchor =
                screenWidth * anchorPosition

            let exitPosition =
                current.x +
                current.width +
                anchor +
                spacing

            return current.center +
                CGFloat(progress) *
                (exitPosition - current.center)
        }

        // Normal lyric scrolling.

        let next = segments[index + 1]

        let interval =
            next.line.timestamp -
            current.line.timestamp

        guard interval > 0 else {

            return next.center
        }

        let progress = min(
            max(
                (position - current.line.timestamp)
                / interval,
                0
            ),
            1
        )

        return current.center +
            CGFloat(progress) *
            (next.center - current.center)
    }
}
