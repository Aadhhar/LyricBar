
import Foundation

struct LyricsResponse: Codable {

    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String
    let duration: Double
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?
}

enum LyricsError: LocalizedError {

    case invalidURL
    case notFound
    case invalidResponse
    case serverError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid lyrics request URL"

        case .notFound:
            return "Lyrics not found"

        case .invalidResponse:
            return "Invalid server response"

        case .serverError(let code):
            return "Server error: \(code)"
        }
    }
}

struct LyricsProvider {

    private let baseURL = "https://lrclib.net/api"

    // MARK: - Main retrieval method

    func fetchLyrics(
        for song: PlaybackInfo
    ) async throws -> LyricsResponse {

        var exactMatch: LyricsResponse?

        // Stage 1: Exact metadata lookup
        do {
            let result = try await fetchExact(for: song)

            if hasSyncedLyrics(result) || result.instrumental {
                return result
            }

            exactMatch = result

        } catch LyricsError.notFound {
            print("Exact lookup failed. Trying search...")
        }

        try Task.checkCancellation()

        // Stage 2: Search-based fallback
        do {
            let candidates = try await search(for: song)

            if let bestMatch = selectBestMatch(
                from: candidates,
                for: song
            ) {
                print("Selected LRCLIB ID:", bestMatch.id)
                print("Album:", bestMatch.albumName)
                print("Duration:", bestMatch.duration)
                print(
                    "Duration difference:",
                    abs(bestMatch.duration - song.duration)
                )

                return bestMatch
            }

        } catch {
            try Task.checkCancellation()

            if let exactMatch {
                return exactMatch
            }

            throw error
        }

        // Stage 3: Return unsynchronised exact match
        if let exactMatch {
            return exactMatch
        }

        throw LyricsError.notFound
    }

    // MARK: - Exact lookup

    private func fetchExact(
        for song: PlaybackInfo
    ) async throws -> LyricsResponse {

        let data = try await request(
            endpoint: "/get",
            parameters: [
                URLQueryItem(
                    name: "track_name",
                    value: song.title
                ),
                URLQueryItem(
                    name: "artist_name",
                    value: song.artist
                ),
                URLQueryItem(
                    name: "album_name",
                    value: song.album
                ),
                URLQueryItem(
                    name: "duration",
                    value: String(song.duration)
                )
            ]
        )

        return try JSONDecoder().decode(
            LyricsResponse.self,
            from: data
        )
    }

    // MARK: - Fallback search

    private func search(
        for song: PlaybackInfo
    ) async throws -> [LyricsResponse] {

        let data = try await request(
            endpoint: "/search",
            parameters: [
                URLQueryItem(
                    name: "track_name",
                    value: song.title
                ),
                URLQueryItem(
                    name: "artist_name",
                    value: song.artist
                )
            ]
        )

        return try JSONDecoder().decode(
            [LyricsResponse].self,
            from: data
        )
    }

    // MARK: - Candidate selection

    private func selectBestMatch(
        from candidates: [LyricsResponse],
        for song: PlaybackInfo
    ) -> LyricsResponse? {

        let validCandidates = candidates.filter { candidate in

            let titleMatches =
                normalise(candidate.trackName)
                == normalise(song.title)

            let artistMatches =
                normalise(candidate.artistName)
                == normalise(song.artist)

            let durationDifference = abs(
                candidate.duration - song.duration
            )

            return titleMatches
                && artistMatches
                && durationDifference <= 10
                && (
                    hasSyncedLyrics(candidate)
                    || candidate.instrumental
                    || !(candidate.plainLyrics ?? "").isEmpty
                )
        }

        return validCandidates.max {
            score($0, for: song) < score($1, for: song)
        }
    }

    private func score(
        _ candidate: LyricsResponse,
        for song: PlaybackInfo
    ) -> Double {

        var score: Double = 0

        if hasSyncedLyrics(candidate) {
            score += 100
        }

        if normalise(candidate.albumName)
            == normalise(song.album) {
            score += 30
        }

        let durationDifference = abs(
            candidate.duration - song.duration
        )

        score -= durationDifference * 10

        return score
    }

    private func hasSyncedLyrics(
        _ candidate: LyricsResponse
    ) -> Bool {

        !(candidate.syncedLyrics ?? "")
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty
    }

    private func normalise(
        _ text: String
    ) -> String {

        text
            .folding(
                options: [
                    .caseInsensitive,
                    .diacriticInsensitive
                ],
                locale: .current
            )
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
    }

    // MARK: - Networking

    private func request(
        endpoint: String,
        parameters: [URLQueryItem]
    ) async throws -> Data {

        var components = URLComponents(
            string: baseURL + endpoint
        )

        components?.queryItems = parameters

        guard let url = components?.url else {
            throw LyricsError.invalidURL
        }

        var request = URLRequest(url: url)

        request.timeoutInterval = 15

        request.setValue(
            "LyricBar/0.1.0",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await URLSession.shared
            .data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw LyricsError.invalidResponse
        }

        if http.statusCode == 404 {
            throw LyricsError.notFound
        }

        guard http.statusCode == 200 else {
            throw LyricsError.serverError(http.statusCode)
        }

        return data
    }
}
