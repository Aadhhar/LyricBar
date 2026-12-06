
import Foundation
import Combine

@MainActor
final class LyricsManager: ObservableObject {

    // MARK: - Published State

    @Published private(set) var lines: [LyricsLine] = []
    @Published private(set) var plainLyrics: String?

    @Published private(set) var isLoading = false
    @Published private(set) var error: String?

    @Published private(set) var trackOffset: Double = 0

    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshError: String?

    // MARK: - Internal State

    private let provider = LyricsProvider()
    private let diskCache = LyricsCache()

    private var cache: [String: LyricsResponse] = [:]
    private var attemptedUpgrades: Set<String> = []

    private var currentTrackID: String?
    private var fetchTask: Task<Void, Never>?

    private var trackOffsets: [String: Double] =
        UserDefaults.standard.dictionary(
            forKey: "lyricsTrackOffsets"
        ) as? [String: Double] ?? [:]

    // MARK: - Track Updates

    func update(for song: PlaybackInfo?) {

        guard let song else {

            fetchTask?.cancel()
            fetchTask = nil

            currentTrackID = nil

            lines = []
            plainLyrics = nil
            error = nil
            trackOffset = 0

            isLoading = false
            isRefreshing = false
            refreshError = nil

            return
        }

        guard song.trackID != currentTrackID else {
            return
        }

        fetchTask?.cancel()
        fetchTask = nil

        currentTrackID = song.trackID
        trackOffset = trackOffsets[song.trackID] ?? 0

        lines = []
        plainLyrics = nil
        error = nil

        isLoading = false
        isRefreshing = false
        refreshError = nil

        // Stage 1: Memory cache

        if let cached = cache[song.trackID] {

            print("Lyrics loaded from memory cache")

            apply(cached)

            upgradeIfNeeded(
                cached,
                for: song
            )

            return
        }

        // Stage 2: Persistent disk cache

        if let cached = diskCache.load(
            for: song.trackID
        ) {

            print("Lyrics loaded from disk cache")

            cache[song.trackID] = cached

            apply(cached)

            upgradeIfNeeded(
                cached,
                for: song
            )

            return
        }

        // Stage 3: Network retrieval

        isLoading = true

        fetchTask = Task {

            do {

                let response = try await provider
                    .fetchLyrics(for: song)

                guard !Task.isCancelled,
                      currentTrackID == song.trackID
                else {
                    return
                }

                cache[song.trackID] = response

                diskCache.save(
                    response,
                    for: song.trackID
                )

                apply(response)

                isLoading = false

                attemptedUpgrades.insert(song.trackID)

            } catch {

                guard !Task.isCancelled,
                      currentTrackID == song.trackID
                else {
                    return
                }

                self.error = error.localizedDescription

                isLoading = false
            }
        }
    }

    // MARK: - Manual Lyrics Refresh

    func refreshLyrics(for song: PlaybackInfo) {

        guard currentTrackID == song.trackID,
              !isRefreshing,
              !isLoading
        else {
            return
        }

        fetchTask?.cancel()

        attemptedUpgrades.insert(song.trackID)

        isRefreshing = true
        refreshError = nil

        fetchTask = Task {

            do {

                let response = try await provider
                    .fetchLyrics(for: song)

                guard !Task.isCancelled,
                      currentTrackID == song.trackID
                else {
                    return
                }

                // Prevent replacing existing lyrics
                // with a lower-quality response.

                if let existing = cache[song.trackID],
                   quality(of: response) < quality(of: existing) {

                    refreshError = "No better lyrics found"

                    isRefreshing = false
                    isLoading = false

                    return
                }

                // Save updated lyrics

                cache[song.trackID] = response

                diskCache.save(
                    response,
                    for: song.trackID
                )

                apply(response)

                isRefreshing = false
                isLoading = false

                print("Lyrics refreshed successfully")

            } catch {

                guard !Task.isCancelled,
                      currentTrackID == song.trackID
                else {
                    return
                }

                // Preserve existing lyrics on failure.

                refreshError = error.localizedDescription

                isRefreshing = false
                isLoading = false
            }
        }
    }

    // MARK: - Automatic Cache Upgrading

    private func upgradeIfNeeded(
        _ response: LyricsResponse,
        for song: PlaybackInfo
    ) {

        guard !response.instrumental,
              !lines.contains(where: { $0.hasWordSync }),
              !attemptedUpgrades.contains(song.trackID)
        else {
            return
        }

        print("Checking for word-synchronised lyrics")

        refreshLyrics(for: song)
    }

    // MARK: - Lyrics Quality

    private func quality(
        of response: LyricsResponse
    ) -> Int {

        if response.instrumental {
            return 0
        }

        // Quality 3: Word synchronisation

        if response.supportsWordSync,
           let raw = response.lyricsfile,
           let parsed = try? LyricsfileParser.parse(raw),
           parsed.contains(where: { $0.hasWordSync }) {

            return 3
        }

        // Quality 2: Line synchronisation

        if let synced = response.syncedLyrics,
           !LRCParser.parse(synced).isEmpty {

            return 2
        }

        // Quality 1: Plain lyrics

        if let plain = response.plainLyrics,
           !plain.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {

            return 1
        }

        // Quality 0: No usable lyrics

        return 0
    }

    // MARK: - Apply Lyrics Response

    private func apply(_ response: LyricsResponse) {

        plainLyrics = response.plainLyrics
        error = nil

        if response.instrumental {

            lines = []
            error = "Instrumental track"

            return
        }

        // Priority 1: Word-synchronised lyrics

        if response.supportsWordSync,
           let raw = response.lyricsfile {

            do {

                let parsed = try LyricsfileParser.parse(raw)

                if !parsed.isEmpty,
                   parsed.contains(where: { $0.hasWordSync }) {

                    lines = parsed

                    let wordCount = parsed.reduce(0) {
                        $0 + ($1.words?.count ?? 0)
                    }

                    print("Lyrics mode: Word sync")
                    print("Lines:", parsed.count)
                    print("Timed words:", wordCount)

                    return
                }

            } catch {

                print("Lyricsfile parsing failed:", error)
            }
        }

        // Priority 2: Line-synchronised lyrics

        if let synced = response.syncedLyrics {

            let parsed = LRCParser.parse(synced)

            if !parsed.isEmpty {

                lines = parsed

                print("Lyrics mode: Line sync")

                return
            }
        }

        // No synchronised lyrics available

        lines = []

        // Priority 3: Plain lyrics

        if let plain = response.plainLyrics,
           !plain.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {

            error = "Synchronised lyrics unavailable"

            return
        }

        error = "No lyrics available"
    }

    // MARK: - Timing Corrections

    func adjustOffset(by amount: Double) {

        guard let trackID = currentTrackID else {
            return
        }

        trackOffset += amount

        trackOffsets[trackID] = trackOffset

        UserDefaults.standard.set(
            trackOffsets,
            forKey: "lyricsTrackOffsets"
        )
    }

    func resetOffset() {
        adjustOffset(by: -trackOffset)
    }

    // MARK: - Playback Synchronisation

    func currentLineIndex(
        at position: TimeInterval
    ) -> Int? {

        let correctedPosition =
            position + trackOffset

        return lines.lastIndex {
            $0.timestamp <= correctedPosition
        }
    }

    func currentLine(
        at position: TimeInterval
    ) -> LyricsLine? {

        guard let index = currentLineIndex(
            at: position
        ) else {
            return nil
        }

        return lines[index]
    }
}
