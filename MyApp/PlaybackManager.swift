
import Foundation
import AppKit
import Combine

@MainActor
final class PlaybackManager: ObservableObject {

    @Published private(set) var playback: PlaybackInfo?

    @Published private(set) var error: String?

    private let provider = SpotifyProvider()

    private var timer: Timer?

    private var subscriptions = Set<AnyCancellable>()

    private var isMonitoring = false

    private var isRefreshing = false

    private var pendingRefresh = false

    private var pendingMetadataRefresh = false

    // MARK: - Polling Configuration

    private let playingInterval: TimeInterval = 1.0

    private let pausedInterval: TimeInterval = 5.0

    private let stoppedInterval: TimeInterval = 5.0

    private let closedInterval: TimeInterval = 30.0

    private let metadataRefreshInterval: TimeInterval = 60.0

    private var lastMetadataRefresh: Date?

    // MARK: - Spotify Notifications

    private let spotifyBundleIdentifier =
        "com.spotify.client"

    private let playbackNotification =
        Notification.Name(
            "com.spotify.client.PlaybackStateChanged"
        )

    private let metadataNotification =
        Notification.Name(
            "com.spotify.client.MetadataChanged"
        )

    // MARK: - Lifecycle

    func start() {

        guard !isMonitoring else {

            return
        }

        isMonitoring = true

        observeSpotifyLifecycle()

        observeSpotifyPlayback()

        refresh(forceMetadata: true)
    }

    func stop() {

        isMonitoring = false

        timer?.invalidate()

        timer = nil

        subscriptions.removeAll()

        pendingRefresh = false

        pendingMetadataRefresh = false

        lastMetadataRefresh = nil

        provider.invalidateMetadata()
    }

    // MARK: - Application Lifecycle

    private func observeSpotifyLifecycle() {

        let center =
            NSWorkspace.shared.notificationCenter

        center.publisher(
            for: NSWorkspace.didLaunchApplicationNotification
        )

        .merge(

            with: center.publisher(
                for: NSWorkspace.didTerminateApplicationNotification
            )
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] notification in

            guard let self,

                  let application =
                    notification.userInfo?[
                        NSWorkspace.applicationUserInfoKey
                    ] as? NSRunningApplication,

                  application.bundleIdentifier ==
                    self.spotifyBundleIdentifier

            else {

                return
            }

            self.provider.invalidateMetadata()

            self.lastMetadataRefresh = nil

            self.refresh(forceMetadata: true)
        }

        .store(in: &subscriptions)
    }

    // MARK: - Distributed Playback Notifications

    private func observeSpotifyPlayback() {

        let center =
            DistributedNotificationCenter.default()

        center.publisher(
            for: playbackNotification
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] _ in

            self?.refresh()
        }

        .store(in: &subscriptions)

        center.publisher(
            for: metadataNotification
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] _ in

            self?.refresh(forceMetadata: true)
        }

        .store(in: &subscriptions)
    }

    // MARK: - Adaptive Polling

    private func scheduleNextRefresh(
        after interval: TimeInterval
    ) {

        timer?.invalidate()

        timer = nil

        guard isMonitoring else {

            return
        }

        let nextTimer = Timer(

            timeInterval: interval,

            repeats: false

        ) { [weak self] _ in

            MainActor.assumeIsolated {

                self?.refresh()
            }
        }

        nextTimer.tolerance = interval * 0.1

        RunLoop.main.add(

            nextTimer,

            forMode: .common
        )

        timer = nextTimer
    }

    // MARK: - Metadata Refresh Policy

    private var metadataRefreshRequired: Bool {

        guard let lastMetadataRefresh else {

            return true
        }

        return Date().timeIntervalSince(
            lastMetadataRefresh
        ) >= metadataRefreshInterval
    }

    // MARK: - Playback Refresh

    private func refresh(
        forceMetadata: Bool = false
    ) {

        guard isMonitoring else {

            return
        }

        // Prevent overlapping or reentrant
        // AppleScript execution.

        guard !isRefreshing else {

            pendingRefresh = true

            pendingMetadataRefresh =
                pendingMetadataRefresh || forceMetadata

            return
        }

        isRefreshing = true

        defer {

            isRefreshing = false

            if pendingRefresh && isMonitoring {

                let force = pendingMetadataRefresh

                pendingRefresh = false

                pendingMetadataRefresh = false

                DispatchQueue.main.async {
                    [weak self] in

                    self?.refresh(
                        forceMetadata: force
                    )
                }
            }
        }

        timer?.invalidate()

        timer = nil

        // Spotify is not running.

        guard provider.isRunning else {

            provider.invalidateMetadata()

            lastMetadataRefresh = nil

            publishPlayback(nil)

            publishError(nil)

            scheduleNextRefresh(
                after: closedInterval
            )

            return
        }

        // Refresh metadata periodically even if
        // Spotify's notifications are missed.

        let shouldRefreshMetadata =
            forceMetadata ||
            metadataRefreshRequired ||
            playback == nil

        let previousTrackID = playback?.trackID

        let newPlayback = provider.fetchPlayback(

            forceMetadata: shouldRefreshMetadata
        )

        guard isMonitoring else {

            return
        }

        // Track metadata was refreshed successfully.

        if let newPlayback,

           shouldRefreshMetadata ||
           previousTrackID != newPlayback.trackID {

            lastMetadataRefresh = Date()
        }

        publishPlayback(newPlayback)

        publishError(provider.lastError)

        // Schedule the next fallback poll.

        let interval: TimeInterval

        switch newPlayback?.state {

        case .playing:

            interval = playingInterval

        case .paused:

            interval = pausedInterval

        case .stopped:

            interval = stoppedInterval

        case nil:

            interval = stoppedInterval
        }

        scheduleNextRefresh(
            after: interval
        )
    }

    // MARK: - Deduplicated Publishing

    private func publishPlayback(
        _ newPlayback: PlaybackInfo?
    ) {

        switch (playback, newPlayback) {

        case (nil, nil):

            return

        case let (old?, new?):

            let metadataChanged =

                old.trackID != new.trackID ||

                old.title != new.title ||

                old.artist != new.artist ||

                old.album != new.album ||

                old.duration != new.duration

            let stateChanged =
                old.state != new.state

            let positionChanged =
                abs(old.position - new.position) > 0.001

            if new.state == .playing ||

                metadataChanged ||

                stateChanged ||

                positionChanged {

                playback = new
            }

        default:

            playback = newPlayback
        }
    }

    private func publishError(
        _ newError: String?
    ) {

        guard error != newError else {

            return
        }

        error = newError
    }
}
