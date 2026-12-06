
import Foundation
import Combine
import Network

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

    // MARK: - Providers

    private let provider = LyricsProvider()

    private let diskCache = LyricsCache()

    // MARK: - Memory Cache

    private var cache: [String: LyricsResponse] = [:]

    private var cacheOrder: [String] = []

    private let memoryCacheLimit = 32

    private var attemptedUpgrades: Set<String> = []

    // MARK: - Current Track

    private var currentTrackID: String?

    private var currentSong: PlaybackInfo?

    // MARK: - Request Lifecycle

    private var fetchTask: Task<Void, Never>?

    private var retryTask: Task<Void, Never>?

    private var requestGeneration = 0

    private var retryAttempt = 0

    private let retryIntervals: [Double] = [
        5, 15, 30, 60
    ]

    private var hasFailedInitialFetch = false

    private var isShutDown = false

    // MARK: - Network Monitoring

    private var networkMonitor: NWPathMonitor?

    private let networkQueue = DispatchQueue(
        label: "com.aadhhar.lyricbar.network"
    )

    private var networkAvailable: Bool?

    // MARK: - Track Offsets

    private var trackOffsets: [String: Double] =

        UserDefaults.standard.dictionary(
            forKey: "lyricsTrackOffsets"
        ) as? [String: Double] ?? [:]

    // MARK: - Initialisation

    init() {

        startNetworkMonitoring()
    }

    // MARK: - Network Monitoring

    private func startNetworkMonitoring() {

        guard networkMonitor == nil else {
            return
        }

        let monitor = NWPathMonitor()

        monitor.pathUpdateHandler = {
            [weak self] path in

            let available =
                path.status == .satisfied

            Task { @MainActor [weak self] in

                self?.handleNetworkChange(
                    available: available
                )
            }
        }

        monitor.start(queue: networkQueue)

        networkMonitor = monitor
    }

    private func handleNetworkChange(
        available: Bool
    ) {

        guard !isShutDown else {
            return
        }

        let previousAvailability =
            networkAvailable

        networkAvailable = available

        if !available {

            retryTask?.cancel()

            retryTask = nil

            return
        }

        // Retry immediately after reconnecting.

        if previousAvailability != true,

           hasFailedInitialFetch,

           !isLoading,

           !isRefreshing,

           let song = currentSong {

            retryAttempt = 0

            beginInitialFetch(for: song)
        }
    }

    // MARK: - LRU Cache

    private func cachedResponse(
        for trackID: String
    ) -> LyricsResponse? {

        guard let response = cache[trackID] else {
            return nil
        }

        touchCacheEntry(trackID)

        return response
    }

    private func touchCacheEntry(
        _ trackID: String
    ) {

        cacheOrder.removeAll {
            $0 == trackID
        }

        cacheOrder.append(trackID)
    }

    private func storeInMemory(
        _ response: LyricsResponse,
        for trackID: String
    ) {

        cache[trackID] = response

        touchCacheEntry(trackID)

        while cacheOrder.count > memoryCacheLimit {

            let oldestTrackID =
                cacheOrder.removeFirst()

            cache.removeValue(
                forKey: oldestTrackID
            )

            attemptedUpgrades.remove(
                oldestTrackID
            )
        }
    }

    private func saveResponse(
        _ response: LyricsResponse,
        for trackID: String
    ) {

        storeInMemory(
            response,
            for: trackID
        )

        diskCache.save(
            response,
            for: trackID
        )
    }

    // MARK: - Request Cancellation

    private func cancelRequests() {

        requestGeneration += 1

        fetchTask?.cancel()

        fetchTask = nil

        retryTask?.cancel()

        retryTask = nil
    }

    private func requestIsCurrent(
        generation: Int,
        trackID: String
    ) -> Bool {

        !isShutDown &&

        !Task.isCancelled &&

        requestGeneration == generation &&

        currentTrackID == trackID
    }

    // MARK: - Track Updates

    func update(for song: PlaybackInfo?) {

        guard !isShutDown else {
            return
        }

        guard let song else {

            cancelRequests()

            currentTrackID = nil

            currentSong = nil

            lines = []

            plainLyrics = nil

            error = nil

            trackOffset = 0

            isLoading = false

            isRefreshing = false

            refreshError = nil

            retryAttempt = 0

            hasFailedInitialFetch = false

            return
        }

        // Retain the most recent playback information.

        currentSong = song

        guard song.trackID != currentTrackID else {
            return
        }

        // Cancel requests belonging to the previous song.

        cancelRequests()

        currentTrackID = song.trackID

        trackOffset =
            trackOffsets[song.trackID] ?? 0

        lines = []

        plainLyrics = nil

        error = nil

        isLoading = false

        isRefreshing = false

        refreshError = nil

        retryAttempt = 0

        hasFailedInitialFetch = false

        // Stage 1: Memory cache

        if let cached = cachedResponse(
            for: song.trackID
        ) {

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

            storeInMemory(
                cached,
                for: song.trackID
            )

            apply(cached)

            upgradeIfNeeded(
                cached,
                for: song
            )

            return
        }

        // Stage 3: Network retrieval

        beginInitialFetch(for: song)
    }

    // MARK: - Initial Lyrics Retrieval

    private func beginInitialFetch(
        for song: PlaybackInfo
    ) {

        guard !isShutDown,

              currentTrackID == song.trackID,

              !isLoading,

              !isRefreshing

        else {
            return
        }

        cancelRequests()

        guard networkAvailable != false else {

            hasFailedInitialFetch = true

            error = "Waiting for network connection"

            return
        }

        let generation = requestGeneration

        isLoading = true

        error = nil

        fetchTask = Task { [weak self] in

            guard let self else {
                return
            }

            do {

                let response = try await self.provider
                    .fetchLyrics(for: song)

                guard self.requestIsCurrent(
                    generation: generation,
                    trackID: song.trackID
                ) else {
                    return
                }

                self.saveResponse(
                    response,
                    for: song.trackID
                )

                self.apply(response)

                self.isLoading = false

                self.hasFailedInitialFetch = false

                self.retryAttempt = 0

                self.attemptedUpgrades.insert(
                    song.trackID
                )

                self.fetchTask = nil

            } catch {

                guard self.requestIsCurrent(
                    generation: generation,
                    trackID: song.trackID
                ) else {
                    return
                }

                self.error =
                    error.localizedDescription

                self.isLoading = false

                self.hasFailedInitialFetch = true

                self.fetchTask = nil

                self.scheduleRetry()
            }
        }
    }

    // MARK: - Automatic Retry

    private func scheduleRetry() {

        retryTask?.cancel()

        retryTask = nil

        guard !isShutDown,

              hasFailedInitialFetch,

              networkAvailable != false,

              retryAttempt < retryIntervals.count,

              let trackID = currentTrackID

        else {
            return
        }

        let delay =
            retryIntervals[retryAttempt]

        retryAttempt += 1

        let generation = requestGeneration

        retryTask = Task {
            @MainActor [weak self] in

            do {

                try await Task.sleep(
                    for: .seconds(delay)
                )

            } catch {

                return
            }

            guard let self,

                  self.requestIsCurrent(
                    generation: generation,
                    trackID: trackID
                  ),

                  self.hasFailedInitialFetch,

                  let song = self.currentSong

            else {
                return
            }

            self.retryTask = nil

            self.beginInitialFetch(
                for: song
            )
        }
    }

    // MARK: - Manual Lyrics Refresh

    func refreshLyrics(
        for song: PlaybackInfo
    ) {

        guard !isShutDown,

              currentTrackID == song.trackID,

              !isRefreshing,

              !isLoading

        else {
            return
        }

        // If the initial fetch failed, manual
        // refresh restarts the retrieval process.

        if hasFailedInitialFetch {

            retryAttempt = 0

            beginInitialFetch(
                for: song
            )

            return
        }

        cancelRequests()

        guard networkAvailable != false else {

            refreshError =
                "No network connection"

            return
        }

        attemptedUpgrades.insert(
            song.trackID
        )

        let generation = requestGeneration

        isRefreshing = true

        refreshError = nil

        fetchTask = Task { [weak self] in

            guard let self else {
                return
            }

            do {

                let response = try await self.provider
                    .fetchLyrics(for: song)

                guard self.requestIsCurrent(
                    generation: generation,
                    trackID: song.trackID
                ) else {
                    return
                }

                // Preserve higher-quality cached lyrics.

                if let existing =
                    self.cache[song.trackID],

                   self.quality(of: response) <
                    self.quality(of: existing) {

                    self.refreshError =
                        "No better lyrics found"

                    self.isRefreshing = false

                    self.fetchTask = nil

                    return
                }

                self.saveResponse(
                    response,
                    for: song.trackID
                )

                self.apply(response)

                self.isRefreshing = false

                self.isLoading = false

                self.fetchTask = nil

                print(
                    "Lyrics refreshed successfully"
                )

            } catch {

                guard self.requestIsCurrent(
                    generation: generation,
                    trackID: song.trackID
                ) else {
                    return
                }

                // Preserve existing lyrics on failure.

                self.refreshError =
                    error.localizedDescription

                self.isRefreshing = false

                self.isLoading = false

                self.fetchTask = nil
            }
        }
    }

    // MARK: - Automatic Cache Upgrading

    private func upgradeIfNeeded(
        _ response: LyricsResponse,
        for song: PlaybackInfo
    ) {

        guard !response.instrumental,

              !lines.contains(
                where: { $0.hasWordSync }
              ),

              !attemptedUpgrades.contains(
                song.trackID
              ),

              networkAvailable != false

        else {
            return
        }

        print(
            "Checking for word-synchronised lyrics"
        )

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

           let parsed =
                try? LyricsfileParser.parse(raw),

           parsed.contains(
                where: { $0.hasWordSync }
           ) {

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

        return 0
    }

    // MARK: - Apply Lyrics Response

    private func apply(
        _ response: LyricsResponse
    ) {

        plainLyrics = response.plainLyrics

        error = nil

        if response.instrumental {

            lines = []

            error = "Instrumental track"

            return
        }

        // Priority 1: Word synchronisation

        if response.supportsWordSync,

           let raw = response.lyricsfile {

            do {

                let parsed =
                    try LyricsfileParser.parse(raw)

                if !parsed.isEmpty,

                   parsed.contains(
                    where: { $0.hasWordSync }
                   ) {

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

                print(
                    "Lyricsfile parsing failed:",
                    error
                )
            }
        }

        // Priority 2: Line synchronisation

        if let synced = response.syncedLyrics {

            let parsed =
                LRCParser.parse(synced)

            if !parsed.isEmpty {

                lines = parsed

                print("Lyrics mode: Line sync")

                return
            }
        }

        lines = []

        // Priority 3: Plain lyrics

        if let plain = response.plainLyrics,

           !plain.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {

            error =
                "Synchronised lyrics unavailable"

            return
        }

        error = "No lyrics available"
    }

    // MARK: - Timing Corrections

    func adjustOffset(by amount: Double) {

        guard let trackID = currentTrackID,

              amount.isFinite

        else {
            return
        }

        let newOffset =
            trackOffset + amount

        guard newOffset.isFinite else {
            return
        }

        trackOffset = newOffset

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

    // MARK: - Resource Cleanup

    func shutdown() {

        guard !isShutDown else {
            return
        }

        isShutDown = true

        cancelRequests()

        networkMonitor?.cancel()

        networkMonitor = nil

        cache.removeAll()

        cacheOrder.removeAll()

        attemptedUpgrades.removeAll()

        currentSong = nil

        currentTrackID = nil

        lines = []

        plainLyrics = nil

        isLoading = false

        isRefreshing = false

        hasFailedInitialFetch = false
    }
}
