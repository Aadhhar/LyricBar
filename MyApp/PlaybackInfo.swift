
import Foundation

enum PlaybackState: String {
    case playing
    case paused
    case stopped
}

struct PlaybackInfo {
    let trackID: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let state: PlaybackState
    let updatedAt: Date

    var estimatedPosition: TimeInterval {
        guard state == .playing else {
            return position
        }

        return min(
            duration,
            position + Date().timeIntervalSince(updatedAt)
        )
    }
}
