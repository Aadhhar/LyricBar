
import Foundation

struct LRCParser {

    static func parse(_ raw: String) -> [LyricsLine] {

        let pattern = #"\[(\d+):(\d+(?:\.\d+)?)\]"#

        guard let regex = try? NSRegularExpression(
            pattern: pattern
        ) else {
            return []
        }

        var result: [LyricsLine] = []

        for line in raw.components(separatedBy: .newlines) {

            let nsLine = line as NSString

            let range = NSRange(
                location: 0,
                length: nsLine.length
            )

            let matches = regex.matches(
                in: line,
                range: range
            )

            guard let lastMatch = matches.last else {
                continue
            }

            let textStart = NSMaxRange(lastMatch.range)

            let text = nsLine.substring(from: textStart)
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

            for match in matches {

                let minutes = Double(
                    nsLine.substring(
                        with: match.range(at: 1)
                    )
                ) ?? 0

                let seconds = Double(
                    nsLine.substring(
                        with: match.range(at: 2)
                    )
                ) ?? 0

                let timestamp = minutes * 60 + seconds

                result.append(
                    LyricsLine(
                        timestamp: timestamp,
                        text: text
                    )
                )
            }
        }

        return result.sorted {
            $0.timestamp < $1.timestamp
        }
    }
}
