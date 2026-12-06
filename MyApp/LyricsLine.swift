
import Foundation

struct LyricsLine: Identifiable, Codable, Equatable {

    let id: UUID

    let timestamp: TimeInterval
    let text: String

    let endTime: TimeInterval?
    let words: [LyricsWord]?

    init(
        timestamp: TimeInterval,
        text: String,
        endTime: TimeInterval? = nil,
        words: [LyricsWord]? = nil
    ) {
        self.id = UUID()
        self.timestamp = timestamp
        self.text = text
        self.endTime = endTime
        self.words = words
    }

    var hasWordSync: Bool {
        !(words ?? []).isEmpty
    }

    func activeWordIndex(
        at position: TimeInterval
    ) -> Int? {
        words?.firstIndex {
            $0.isActive(at: position)
        }
    }
}
