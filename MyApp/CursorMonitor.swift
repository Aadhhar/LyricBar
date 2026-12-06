
import AppKit

@MainActor
final class CursorMonitor {

    private var timer: Timer?

    private var globalMonitor: Any?

    private var localMonitor: Any?

    private var wasInside: Bool?

    private var monitoredRegion: NSRect?

    private(set) var isMonitoring = false

    var onVisibilityChanged: ((Bool) -> Void)?

    // MARK: - Display Configuration

    func configure(
        for configuration: DisplayManager.Configuration
    ) {

        monitoredRegion = NSRect(

            x: configuration.screenFrame.minX,

            y: configuration.screenFrame.maxY -
                configuration.overlayHeight,

            width: configuration.screenWidth,

            height: configuration.overlayHeight
        )

        wasInside = nil

        if isMonitoring {

            checkCursor()
        }
    }

    // MARK: - Start Monitoring

    func start() {

        guard !isMonitoring else {

            return
        }

        isMonitoring = true

        wasInside = nil

        let eventMask: NSEvent.EventTypeMask = [

            .mouseMoved,

            .leftMouseDragged,

            .rightMouseDragged,

            .otherMouseDragged
        ]

        // Events outside LyricBar.

        globalMonitor =
            NSEvent.addGlobalMonitorForEvents(
                matching: eventMask
            ) { [weak self] _ in

                Task { @MainActor in

                    self?.checkCursor()
                }
            }

        // Events inside LyricBar.

        localMonitor =
            NSEvent.addLocalMonitorForEvents(
                matching: eventMask
            ) { [weak self] event in

                MainActor.assumeIsolated {

                    self?.checkCursor()
                }

                return event
            }

        // Fallback polling.

        let timer = Timer(

            timeInterval: 0.25,

            repeats: true

        ) { [weak self] timer in

            MainActor.assumeIsolated {

                guard let self else {

                    timer.invalidate()

                    return
                }

                self.checkCursor()
            }
        }

        timer.tolerance = 0.05

        RunLoop.main.add(

            timer,

            forMode: .common
        )

        self.timer = timer

        checkCursor()
    }

    // MARK: - Stop Monitoring

    func stop() {

        isMonitoring = false

        timer?.invalidate()

        timer = nil

        if let globalMonitor {

            NSEvent.removeMonitor(globalMonitor)

            self.globalMonitor = nil
        }

        if let localMonitor {

            NSEvent.removeMonitor(localMonitor)

            self.localMonitor = nil
        }

        wasInside = nil
    }

    // MARK: - Monitoring Region

    private func currentRegion() -> NSRect? {

        // Use the explicitly configured display.

        if let monitoredRegion {

            return monitoredRegion
        }

        // Temporary fallback for compatibility
        // with the existing OverlayManager.

        guard let screen = NSScreen.main else {

            return nil
        }

        let height = max(

            screen.safeAreaInsets.top,

            NSStatusBar.system.thickness
        )

        return NSRect(

            x: screen.frame.minX,

            y: screen.frame.maxY - height,

            width: screen.frame.width,

            height: height
        )
    }

    // MARK: - Cursor Detection

    private func checkCursor() {

        guard isMonitoring,

              let region = currentRegion()

        else {

            return
        }

        let cursor = NSEvent.mouseLocation

        let isInside =

            cursor.x >= region.minX &&

            cursor.x <= region.maxX &&

            cursor.y >= region.minY &&

            cursor.y <= region.maxY + 1

        // Notify only when visibility changes.

        guard wasInside != isInside else {

            return
        }

        wasInside = isInside

        onVisibilityChanged?(!isInside)
    }
}
