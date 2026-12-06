
import Foundation

struct LyricsCache {

    private let directory: URL

    init() {
        directory = FileManager.default
            .urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]
            .appendingPathComponent("LyricBar")
            .appendingPathComponent("LyricsCache")

        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
    }

    private func fileURL(for trackID: String) -> URL {

        let filename = trackID
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")

        return directory
            .appendingPathComponent(filename)
            .appendingPathExtension("json")
    }

    func load(for trackID: String) -> LyricsResponse? {

        guard let data = try? Data(
            contentsOf: fileURL(for: trackID)
        ) else {
            return nil
        }

        return try? JSONDecoder().decode(
            LyricsResponse.self,
            from: data
        )
    }

    func save(
        _ response: LyricsResponse,
        for trackID: String
    ) {
        do {
            let data = try JSONEncoder().encode(response)

            try data.write(
                to: fileURL(for: trackID),
                options: .atomic
            )

        } catch {
            print("Lyrics cache error:", error)
        }
    }

    func remove(for trackID: String) {
        try? FileManager.default.removeItem(
            at: fileURL(for: trackID)
        )
    }
}
