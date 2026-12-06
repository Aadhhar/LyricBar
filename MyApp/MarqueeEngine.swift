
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

    // MARK: - Appearance

    let font = NSFont.systemFont(
        ofSize: 16,
        weight: .medium
    )

    let spacing: CGFloat = 65
    let wordSpacing: CGFloat = 4
    let wordScale: CGFloat = 1.2

    private let bitmapScale: CGFloat = 3

    // MARK: - State

    private(set) var segments: [Segment] = []

    private(set) var revision: Int = 0

    private var previousLines: [LyricsLine] = []

    private var bitmapCache: [String: TextBitmap] = [:]

    // MARK: - Layout

    func update(lines: [LyricsLine]) {

        guard lines != previousLines else {
            return
        }

        previousLines = lines

        segments.removeAll()
        bitmapCache.removeAll()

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
        screenWidth: CGFloat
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

        // MARK: Final Lyric Exit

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

            // Match the renderer's 85% screen anchor.

            let anchor = screenWidth * 0.85

            // Move the rightmost edge of the final
            // lyric beyond the left screen boundary.

            let exitPosition =
                current.x +
                current.width +
                anchor +
                spacing

            return current.center +
                CGFloat(progress) *
                (exitPosition - current.center)
        }

        // MARK: Normal Lyric Scrolling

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
