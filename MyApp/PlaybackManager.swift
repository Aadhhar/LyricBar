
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

    private var monitoringGeneration = 0

    // MARK: - Polling Configuration

    private let playingInterval: TimeInterval = 1.0
    private let pausedInterval: TimeInterval = 5.0
    private let stoppedInterval: TimeInterval = 5.0
    private let closedInterval: TimeInterval = 30.0

    private let metadataRefreshInterval: TimeInterval = 60.0

    private var lastMetadataRefresh: Date?

    // MARK: - Failure Recovery

    private var consecutiveFailures = 0

    private let failureIntervals: [TimeInterval] = [
        2, 4, 8, 16, 30
    ]

    private var nextRetryTime: TimeInterval?

    private var uptime: TimeInterval {

        ProcessInfo.processInfo.systemUptime
    }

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

        monitoringGeneration += 1

        isMonitoring = true

        resetFailureState()

        observeSpotifyLifecycle()

        observeSpotifyPlayback()

        refresh(
            forceMetadata: true,
            bypassBackoff: true
        )
    }

    func stop() {

        monitoringGeneration += 1

        isMonitoring = false

        timer?.invalidate()
        timer = nil

        subscriptions.removeAll()

        pendingRefresh = false
        pendingMetadataRefresh = false

        lastMetadataRefresh = nil

        resetFailureState()

        provider.invalidateMetadata()
    }

    // MARK: - Failure Management

    private func resetFailureState() {

        consecutiveFailures = 0

        nextRetryTime = nil
    }

    private func handleFailure() {

        consecutiveFailures = min(
            consecutiveFailures + 1,
            failureIntervals.count
        )

        let interval =
            failureIntervals[consecutiveFailures - 1]

        nextRetryTime = uptime + interval

        lastMetadataRefresh = nil

        provider.invalidateMetadata()

        // Hide potentially incorrect lyrics.

        publishPlayback(nil)

        publishError(
            provider.lastError ??
            "Unable to communicate with Spotify"
        )

        scheduleNextRefresh(after: interval)
    }

    // MARK: - Application Lifecycle

    private func observeSpotifyLifecycle() {

        let center =
            NSWorkspace.shared.notificationCenter

        center.publisher(
            for:
                NSWorkspace
                .didLaunchApplicationNotification
        )

        .merge(
            with: center.publisher(
                for:
                    NSWorkspace
                    .didTerminateApplicationNotification
            )
        )

        .receive(on: RunLoop.main)

        .sink { [weak self] notification in

            guard let self,

                  self.isMonitoring,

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

            self.resetFailureState()

            self.refresh(
                forceMetadata: true,
                bypassBackoff: true
            )
        }

        .store(in: &subscriptions)
    }

    // MARK: - Distributed Notifications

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

        let generation = monitoringGeneration

        let nextTimer = Timer(
            timeInterval: interval,
            repeats: false
        ) { [weak self] _ in

            MainActor.assumeIsolated {

                guard let self,

                      self.isMonitoring,

                      self.monitoringGeneration ==
                        generation

                else {
                    return
                }

                self.refresh()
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
        forceMetadata: Bool = false,
        bypassBackoff: Bool = false
    ) {

        guard isMonitoring else {
            return
        }

        // Coalesce reentrant refresh requests.

        guard !isRefreshing else {

            pendingRefresh = true

            pendingMetadataRefresh =
                pendingMetadataRefresh ||
                forceMetadata

            return
        }

        // Spotify may have terminated during backoff.

        guard provider.isRunning else {

            resetFailureState()

            provider.invalidateMetadata()

            lastMetadataRefresh = nil

            publishPlayback(nil)

            publishError(nil)

            scheduleNextRefresh(
                after: closedInterval
            )

            return
        }

        // Prevent repeated notifications from
        // bypassing an active failure backoff.

        if !bypassBackoff,

           let nextRetryTime,

           uptime < nextRetryTime {

            if timer == nil ||
                timer?.isValid == false {

                scheduleNextRefresh(
                    after: max(
                        0.05,
                        nextRetryTime - uptime
                    )
                )
            }

            return
        }

        let generation = monitoringGeneration

        isRefreshing = true

        defer {

            isRefreshing = false

            if pendingRefresh && isMonitoring {

                let force = pendingMetadataRefresh

                let pendingGeneration =
                    monitoringGeneration

                pendingRefresh = false
                pendingMetadataRefresh = false

                DispatchQueue.main.async {
                    [weak self] in

                    guard let self,

                          self.monitoringGeneration ==
                            pendingGeneration

                    else {
                        return
                    }

                    self.refresh(
                        forceMetadata: force
                    )
                }
            }
        }

        timer?.invalidate()

        timer = nil

        let shouldRefreshMetadata =

            forceMetadata ||

            metadataRefreshRequired ||

            playback == nil ||

            consecutiveFailures > 0

        let previousTrackID =
            playback?.trackID

        let newPlayback = provider.fetchPlayback(
            forceMetadata: shouldRefreshMetadata
        )

        // Discard refresh results from an obsolete
        // monitoring session.

        guard isMonitoring,

              monitoringGeneration == generation

        else {
            return
        }

        // MARK: Spotify Communication Failure

        guard let newPlayback else {

            // A nil result without an error may
            // indicate no active track.

            if provider.lastError != nil {

                handleFailure()

            } else {

                resetFailureState()

                publishPlayback(nil)

                publishError(nil)

                scheduleNextRefresh(
                    after: stoppedInterval
                )
            }

            return
        }

        // MARK: Successful Recovery

        resetFailureState()

        if shouldRefreshMetadata ||

            previousTrackID != newPlayback.trackID {

            lastMetadataRefresh = Date()
        }

        publishPlayback(newPlayback)

        publishError(provider.lastError)

        // MARK: Normal Polling

        let interval: TimeInterval

        switch newPlayback.state {

        case .playing:

            interval = playingInterval

        case .paused:

            interval = pausedInterval

        case .stopped:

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
                abs(
                    old.position - new.position
                ) > 0.001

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
