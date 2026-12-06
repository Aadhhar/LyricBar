
import AppKit

@MainActor
final class CursorMonitor {

    private var timer: Timer?

    private var globalMonitor: Any?
    private var localMonitor: Any?

    private var wasInside: Bool?

    private(set) var isMonitoring = false

    var onVisibilityChanged: ((Bool) -> Void)?

    // MARK: - Lifecycle

    func start() {

        guard !isMonitoring else {
            return
        }

        isMonitoring = true

        wasInside = nil

        // Mouse movement outside LyricBar.

        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [
                .mouseMoved,
                .leftMouseDragged,
                .rightMouseDragged,
                .otherMouseDragged
            ]
        ) { [weak self] _ in

            Task { @MainActor [weak self] in

                self?.checkCursor()
            }
        }

        // Mouse movement inside LyricBar.

        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [
                .mouseMoved,
                .leftMouseDragged,
                .rightMouseDragged,
                .otherMouseDragged
            ]
        ) { [weak self] event in

            MainActor.assumeIsolated {

                self?.checkCursor()
            }

            return event
        }

        // Fallback for missed mouse events.

        let fallbackTimer = Timer(
            timeInterval: 0.25,
            repeats: true
        ) { [weak self] _ in

            MainActor.assumeIsolated {

                self?.checkCursor()
            }
        }

        fallbackTimer.tolerance = 0.05

        RunLoop.main.add(
            fallbackTimer,
            forMode: .common
        )

        timer = fallbackTimer

        checkCursor()
    }

    func stop() {

        guard isMonitoring else {
            return
        }

        isMonitoring = false

        timer?.invalidate()

        timer = nil

        if let globalMonitor {

            NSEvent.removeMonitor(globalMonitor)
        }

        if let localMonitor {

            NSEvent.removeMonitor(localMonitor)
        }

        globalMonitor = nil

        localMonitor = nil

        wasInside = nil
    }

    // MARK: - Cursor Detection

    private func checkCursor() {

        guard isMonitoring,
              let screen = NSScreen.main
        else {
            return
        }

        let mouse = NSEvent.mouseLocation

        let height = screen.safeAreaInsets.top

        let isInside =
            mouse.x >= screen.frame.minX &&
            mouse.x <= screen.frame.maxX &&
            mouse.y >= screen.frame.maxY - height &&
            mouse.y <= screen.frame.maxY + 1

        guard isInside != wasInside else {
            return
        }

        wasInside = isInside

        onVisibilityChanged?(!isInside)
    }
}
