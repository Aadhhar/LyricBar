
import Foundation
import Yams

struct LyricsfileParser {

    // MARK: - YAML Models

    private struct Document: Decodable {
        let lines: [RawLine]?
    }

    private struct RawLine: Decodable {
        let text: String
        let start_ms: Int?
        let end_ms: Int?
        let words: [RawWord]?
    }

    private struct RawWord: Decodable {
        let text: String
        let start_ms: Int?
        let end_ms: Int?
    }

    // MARK: - Parser

    static func parse(
        _ raw: String
    ) throws -> [LyricsLine] {

        let document = try YAMLDecoder().decode(
            Document.self,
            from: raw
        )

        let rawLines = (document.lines ?? [])
            .filter { $0.start_ms != nil }
            .sorted {
                ($0.start_ms ?? 0) <
                ($1.start_ms ?? 0)
            }

        let rawWords = rawLines.flatMap {
            $0.words ?? []
        }

        // Diagnostics

        print("YAML lines:", rawLines.count)
        print("Raw words:", rawWords.count)

        print("Words with start time:",
              rawWords.filter {
                  $0.start_ms != nil
              }.count)

        print("Words with end time:",
              rawWords.filter {
                  $0.end_ms != nil
              }.count)

        var result: [LyricsLine] = []

        for (lineIndex, rawLine) in
            rawLines.enumerated() {

            guard let start = rawLine.start_ms,
                  start >= 0
            else {
                continue
            }

            // Infer missing line end time

            let nextLineStart =
                lineIndex + 1 < rawLines.count
                ? rawLines[lineIndex + 1].start_ms
                : nil

            let lineEnd =
                rawLine.end_ms ??
                nextLineStart ??
                (start + 4000)

            let sourceWords = rawLine.words ?? []

            var words: [LyricsWord] = []

            for (wordIndex, word) in
                sourceWords.enumerated() {

                guard let wordStart = word.start_ms,
                      wordStart >= 0
                else {
                    continue
                }

                // Infer missing word end time

                let nextWordStart = sourceWords
                    .dropFirst(wordIndex + 1)
                    .compactMap { $0.start_ms }
                    .first

                let inferredEnd =
                    word.end_ms ??
                    nextWordStart ??
                    lineEnd

                let wordEnd = max(
                    wordStart + 1,
                    inferredEnd
                )

                words.append(
                    LyricsWord(
                        text: word.text,
                        startTime:
                            Double(wordStart) / 1000,
                        endTime:
                            Double(wordEnd) / 1000
                    )
                )
            }

            result.append(
                LyricsLine(
                    timestamp: Double(start) / 1000,
                    text: rawLine.text,
                    endTime: Double(lineEnd) / 1000,
                    words: words.isEmpty
                        ? nil
                        : words
                )
            )
        }

        let parsedWordCount = result.reduce(0) {
            $0 + ($1.words?.count ?? 0)
        }

        print("Parsed lines:", result.count)
        print("Parsed words:", parsedWordCount)

        return result
    }
}
