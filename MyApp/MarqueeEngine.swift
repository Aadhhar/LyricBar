
import AppKit

@MainActor
final class MarqueeEngine {

    struct Segment {
        let line: LyricsLine
        let x: CGFloat
        let width: CGFloat

        var center: CGFloat {
            x + width / 2
        }
    }

    private(set) var segments: [Segment] = []
    private var previousLines: [LyricsLine] = []

    let font = NSFont.systemFont(
        ofSize: 16,
        weight: .medium
    )

    let spacing: CGFloat = 65

    func update(lines: [LyricsLine]) {

        guard lines != previousLines else {
            return
        }

        previousLines = lines
        segments = []

        var x: CGFloat = 0

        for line in lines {

            let text = line.text.isEmpty
                ? "♪"
                : line.text

            let width = (text as NSString).size(
                withAttributes: [.font: font]
            ).width

            segments.append(
                Segment(
                    line: line,
                    x: x,
                    width: width
                )
            )

            x += width + spacing
        }
    }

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

        guard let index = activeIndex(at: position) else {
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
