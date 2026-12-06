
import AppKit

@MainActor
final class CursorMonitor {

    private var timer: Timer?
    private var wasInside = false

    var onVisibilityChanged: ((Bool) -> Void)?

    func start() {
        timer?.invalidate()

        checkCursor()

        timer = Timer.scheduledTimer(
            withTimeInterval: 1.0 / 60.0,
            repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkCursor()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func checkCursor() {
        guard let screen = NSScreen.main else { return }

        let mouse = NSEvent.mouseLocation
        let height = screen.safeAreaInsets.top

        let topBar = NSRect(
            x: screen.frame.minX,
            y: screen.frame.maxY - height,
            width: screen.frame.width,
            height: height
        )

        let isInside = topBar.contains(mouse)

        guard isInside != wasInside else { return }

        wasInside = isInside
        onVisibilityChanged?(!isInside)
    }
}
