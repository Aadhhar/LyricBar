
import AppKit

@MainActor
final class SpotifyProvider {

    var lastError: String?

    private let source = """
    tell application "Spotify"
        return {id of current track, name of current track, artist of current track, album of current track, duration of current track, player position, player state as string}
    end tell
    """

    func fetchPlayback() -> PlaybackInfo? {

        lastError = nil

        let running = !NSRunningApplication
            .runningApplications(
                withBundleIdentifier: "com.spotify.client"
            ).isEmpty

        guard running else {
            return nil
        }

        guard let script = NSAppleScript(source: source) else {
            lastError = "Could not create AppleScript"
            return nil
        }

        var error: NSDictionary?

        let result = script.executeAndReturnError(&error)

        if let error {
            lastError = error.description
            print("Spotify error:", error)
            return nil
        }

        guard result.numberOfItems == 7,
              let trackID = result.atIndex(1)?.stringValue,
              let title = result.atIndex(2)?.stringValue,
              let artist = result.atIndex(3)?.stringValue,
              let album = result.atIndex(4)?.stringValue,
              let duration = result.atIndex(5),
              let position = result.atIndex(6),
              let stateString = result.atIndex(7)?.stringValue
        else {
            return nil
        }

        return PlaybackInfo(
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            duration: Double(duration.int32Value) / 1000,
            position: position.doubleValue,
            state: PlaybackState(rawValue: stateString)
                ?? .stopped,
            updatedAt: Date()
        )
    }
}
