
import AppKit

@MainActor
final class SpotifyProvider {

    private(set) var lastError: String?

    private let bundleIdentifier = "com.spotify.client"

    // MARK: - AppleScript Sources

    private let fullSource = """
    tell application "Spotify"
        return {id of current track, name of current track, artist of current track, album of current track, duration of current track, player position, player state as string}
    end tell
    """

    private let lightweightSource = """
    tell application "Spotify"
        return {id of current track, player position, player state as string}
    end tell
    """

    // MARK: - Script Cache

    private var fullScript: NSAppleScript?

    private var lightweightScript: NSAppleScript?

    // MARK: - Metadata Cache

    private struct TrackMetadata {

        let trackID: String

        let title: String

        let artist: String

        let album: String

        let duration: TimeInterval
    }

    private var cachedMetadata: TrackMetadata?

    // MARK: - Application State

    var isRunning: Bool {

        !NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        )
        .isEmpty
    }

    // MARK: - Cache Management

    func invalidateMetadata() {

        cachedMetadata = nil
    }

    // MARK: - AppleScript Compilation

    private func compileScript(
        source: String
    ) -> NSAppleScript? {

        guard let script = NSAppleScript(
            source: source
        ) else {

            lastError = "Could not create AppleScript"

            return nil
        }

        var error: NSDictionary?

        guard script.compileAndReturnError(&error) else {

            lastError =
                error?.description ??
                "Could not compile AppleScript"

            return nil
        }

        return script
    }

    private func getFullScript() -> NSAppleScript? {

        if let fullScript {

            return fullScript
        }

        let script = compileScript(
            source: fullSource
        )

        fullScript = script

        return script
    }

    private func getLightweightScript() -> NSAppleScript? {

        if let lightweightScript {

            return lightweightScript
        }

        let script = compileScript(
            source: lightweightSource
        )

        lightweightScript = script

        return script
    }

    // MARK: - Script Execution

    private func execute(
        _ script: NSAppleScript
    ) -> NSAppleEventDescriptor? {

        var error: NSDictionary?

        let result = script.executeAndReturnError(
            &error
        )

        if let error {

            lastError = error.description

            return nil
        }

        return result
    }

    // MARK: - Playback Retrieval

    func fetchPlayback(
        forceMetadata: Bool = false
    ) -> PlaybackInfo? {

        lastError = nil

        guard isRunning else {

            invalidateMetadata()

            return nil
        }

        if forceMetadata || cachedMetadata == nil {

            return fetchFullPlayback()
        }

        return fetchLightweightPlayback()
    }

    // MARK: - Full Playback Retrieval

    private func fetchFullPlayback() -> PlaybackInfo? {

        guard isRunning else {

            invalidateMetadata()

            return nil
        }

        guard let script = getFullScript(),

              let result = execute(script)

        else {

            return nil
        }

        let updatedAt = Date()

        guard result.numberOfItems == 7,

              let trackID =
                result.atIndex(1)?.stringValue,

              let title =
                result.atIndex(2)?.stringValue,

              let artist =
                result.atIndex(3)?.stringValue,

              let album =
                result.atIndex(4)?.stringValue,

              let duration =
                result.atIndex(5),

              let position =
                result.atIndex(6),

              let stateString =
                result.atIndex(7)?.stringValue

        else {

            lastError = "Invalid Spotify response"

            return nil
        }

        let metadata = TrackMetadata(

            trackID: trackID,

            title: title,

            artist: artist,

            album: album,

            duration:
                Double(duration.int32Value) / 1000
        )

        cachedMetadata = metadata

        lastError = nil

        return PlaybackInfo(

            trackID: metadata.trackID,

            title: metadata.title,

            artist: metadata.artist,

            album: metadata.album,

            duration: metadata.duration,

            position: position.doubleValue,

            state:
                PlaybackState(rawValue: stateString)
                ?? .stopped,

            updatedAt: updatedAt
        )
    }

    // MARK: - Lightweight Playback Retrieval

    private func fetchLightweightPlayback() -> PlaybackInfo? {

        guard let script = getLightweightScript(),

              let result = execute(script)

        else {

            return nil
        }

        let updatedAt = Date()

        guard result.numberOfItems == 3,

              let trackID =
                result.atIndex(1)?.stringValue,

              let position =
                result.atIndex(2),

              let stateString =
                result.atIndex(3)?.stringValue

        else {

            lastError = "Invalid Spotify playback response"

            return nil
        }

        // A track change requires fresh metadata.

        guard let metadata = cachedMetadata,

              metadata.trackID == trackID

        else {

            return fetchFullPlayback()
        }

        return PlaybackInfo(

            trackID: metadata.trackID,

            title: metadata.title,

            artist: metadata.artist,

            album: metadata.album,

            duration: metadata.duration,

            position: position.doubleValue,

            state:
                PlaybackState(rawValue: stateString)
                ?? .stopped,

            updatedAt: updatedAt
        )
    }
}
