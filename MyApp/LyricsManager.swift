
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
        error = nil
        lines = []

        if response.instrumental {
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

            lines = LRCParser.parse(synced)

            if !lines.isEmpty {
                print("Lyrics mode: Line sync")
                return
            }
        }

        // Priority 3: Plain lyrics

        if let plain = response.plainLyrics,
           !plain.isEmpty {

            error = "Synchronised lyrics unavailable"
            return
        }

        error = "No lyrics available"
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
