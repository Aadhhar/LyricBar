
import Foundation
import Combine

@MainActor
final class PlaybackManager: ObservableObject {

    @Published private(set) var playback: PlaybackInfo?
    @Published private(set) var error: String?

    private let provider = SpotifyProvider()
    private var timer: Timer?

    func start() {
        timer?.invalidate()

        refresh()

        timer = Timer.scheduledTimer(
            withTimeInterval: 1.0,
            repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        playback = provider.fetchPlayback()
        error = provider.lastError
    }
}
