
import Foundation
import Combine

@MainActor
final class LyricsManager: ObservableObject {

    @Published private(set) var lines: [LyricsLine] = []
    @Published private(set) var plainLyrics: String?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var trackOffset: Double = 0
    private let diskCache = LyricsCache()

    private var trackOffsets: [String: Double] =
        UserDefaults.standard.dictionary(
            forKey: "lyricsTrackOffsets"
        ) as? [String: Double] ?? [:]

    private let provider = LyricsProvider()

    private var cache: [String: LyricsResponse] = [:]

    private var currentTrackID: String?
    private var fetchTask: Task<Void, Never>?
    
    func adjustOffset(by amount: Double) {
        guard let trackID = currentTrackID else { return }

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

    func update(for song: PlaybackInfo?) {

        guard let song else {
            fetchTask?.cancel()
            currentTrackID = nil
            lines = []
            plainLyrics = nil
            error = nil
            isLoading = false
            return
        }

        guard song.trackID != currentTrackID else {
            return
        }

        fetchTask?.cancel()

        currentTrackID = song.trackID
        trackOffset = trackOffsets[song.trackID] ?? 0

        lines = []
        plainLyrics = nil
        error = nil
        isLoading = false

        if let cached = cache[song.trackID] {
            apply(cached)
            return
        }
        
        if let cached = diskCache.load(for: song.trackID) {

            print("Lyrics loaded from disk cache")

            cache[song.trackID] = cached
            apply(cached)

            return
        }
        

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
                diskCache.save(response, for: song.trackID)

                apply(response)

                isLoading = false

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

    private func apply(_ response: LyricsResponse) {

        plainLyrics = response.plainLyrics

        if response.instrumental {
            lines = []
            error = "Instrumental track"
            return
        }

        if let synced = response.syncedLyrics {
            lines = LRCParser.parse(synced)
        } else {
            lines = []
            error = "Synchronised lyrics unavailable"
        }
    }

    func currentLineIndex(
        at position: TimeInterval
    ) -> Int? {

        let correctedPosition = position + trackOffset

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
