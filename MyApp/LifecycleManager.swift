//
//  LifecycleManager.swift
//  MyApp
//
//  Created by Aadhhar on 07/12/26.
//



import AppKit
import Combine

@MainActor
final class LifecycleManager {

    private let playbackManager: PlaybackManager

    private let overlayManager: OverlayManager

    private var subscriptions = Set<AnyCancellable>()

    private var wakeTask: Task<Void, Never>?

    private(set) var isSleeping = false

    private(set) var isMonitoring = false

    // MARK: - Initialisation

    init(
        playbackManager: PlaybackManager,
        overlayManager: OverlayManager
    ) {

        self.playbackManager = playbackManager

        self.overlayManager = overlayManager
    }

    // MARK: - Lifecycle Monitoring

    func start() {

        guard !isMonitoring else {
            return
        }

        isMonitoring = true

        let notifications =
            NSWorkspace.shared.notificationCenter

        notifications.publisher(
            for: NSWorkspace.willSleepNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in

            self?.handleSleep()
        }
        .store(in: &subscriptions)

        notifications.publisher(
            for: NSWorkspace.didWakeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in

            self?.handleWake()
        }
        .store(in: &subscriptions)
    }

    func stop() {

        isMonitoring = false

        wakeTask?.cancel()

        wakeTask = nil

        subscriptions.removeAll()
    }

    // MARK: - Sleep

    private func handleSleep() {

        wakeTask?.cancel()

        wakeTask = nil

        guard !isSleeping else {
            return
        }

        isSleeping = true

        overlayManager.suspend()

        playbackManager.stop()
    }

    // MARK: - Wake

    private func handleWake() {

        guard isMonitoring else {
            return
        }

        wakeTask?.cancel()

        wakeTask = Task { @MainActor [weak self] in

            // Allow macOS display services and
            // Spotify to begin recovering.

            do {

                try await Task.sleep(
                    for: .milliseconds(750)
                )

            } catch {

                return
            }

            guard let self,

                  !Task.isCancelled,

                  self.isMonitoring

            else {
                return
            }

            self.isSleeping = false

            // Fetch fresh playback information
            // before making lyrics visible.

            self.playbackManager.start()

            self.overlayManager.resume()

            self.wakeTask = nil
        }
    }
}
