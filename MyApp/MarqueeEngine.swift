
import AppKit

@MainActor
final class MarqueeEngine {

    // MARK: - Layout Models

    struct WordSegment {
        let word: LyricsWord
        let x: CGFloat
        let width: CGFloat
        let reservedWidth: CGFloat
    }

    struct Segment {
        let line: LyricsLine
        let x: CGFloat
        let width: CGFloat
        let words: [WordSegment]

        var center: CGFloat {
            x + width / 2
        }
    }

    // MARK: - Appearance

    let font = NSFont.systemFont(
        ofSize: 16,
        weight: .medium
    )

    let spacing: CGFloat = 65
    let wordSpacing: CGFloat = 4
    let wordScale: CGFloat = 1.2

    // MARK: - State

    private(set) var segments: [Segment] = []
    private var previousLines: [LyricsLine] = []

    // MARK: - Layout

    func update(lines: [LyricsLine]) {

        guard lines != previousLines else {
            return
        }

        previousLines = lines
        segments = []

        var x: CGFloat = 0

        for line in lines {

            var wordSegments: [WordSegment] = []
            var lineWidth: CGFloat = 0

            if let words = line.words,
               !words.isEmpty {

                var wordX: CGFloat = 0

                for word in words {

                    let text = word.text
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines
                        )

                    let width = measure(text)

                    let reservedWidth =
                        width * wordScale

                    wordSegments.append(
                        WordSegment(
                            word: word,
                            x: wordX,
                            width: width,
                            reservedWidth: reservedWidth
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

                lineWidth = measure(text)
            }

            segments.append(
                Segment(
                    line: line,
                    x: x,
                    width: lineWidth,
                    words: wordSegments
                )
            )

            x += lineWidth + spacing
        }
    }

    private func measure(_ text: String) -> CGFloat {

        (text as NSString).size(
            withAttributes: [.font: font]
        ).width
    }

    // MARK: - Playback

    func activeIndex(
        at position: TimeInterval
    ) -> Int? {

        segments.lastIndex {
            $0.line.timestamp <= position
        }
    }

    func scrollPosition(
        at position: TimeInterval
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

        guard index + 1 < segments.count else {
            return current.center
        }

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
