
import Foundation

struct LyricsWord: Codable, Equatable {

    let text: String

    let startTime: TimeInterval
    let endTime: TimeInterval

    var duration: TimeInterval {
        max(0, endTime - startTime)
    }

    func isActive(at position: TimeInterval) -> Bool {
        position >= startTime && position < endTime
    }
}
