
import AppKit

@MainActor
final class CursorMonitor {

    private var timer: Timer?
    private var wasInside = false

    var onVisibilityChanged: ((Bool) -> Void)?

    func start() {

        timer?.invalidate()

        checkCursor()

        let refreshTimer = Timer(
            timeInterval: 1.0 / 60.0,
            repeats: true
        ) { [weak self] _ in

            MainActor.assumeIsolated {
                self?.checkCursor()
            }
        }

        RunLoop.main.add(
            refreshTimer,
            forMode: .common
        )

        timer = refreshTimer
    }

    func stop() {

        timer?.invalidate()
        timer = nil
    }

    private func checkCursor() {

        guard let screen = NSScreen.main else {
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
