import AppKit
import ShelfCore

/// Watches for drags that start in other apps, and shows or hides the shelf.
///
/// Mouse events and a 0.1-second timer both feed the same check, so detection survives if either one stops.
final class DragWatcher {
    private let shelf: ShelfController
    private let pasteboard = NSPasteboard(name: .drag)
    private lazy var tracker = DragTracker(changeCount: pasteboard.changeCount)
    private var monitor: Any?
    private var timer: Timer?
    private var observers: [any NSObjectProtocol] = []

    init(shelf: ShelfController) { self.shelf = shelf }

    func start() {
        restart()
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restart() }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restart(); self?.shelf.returnToCorner() }
            },
        ]
    }

    /// Called after wake, after a display change, and when the shelf is opened from the menu.
    func restart() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        logger.notice("Monitoring: \(self.monitor != nil)")
    }

    private func check() {
        let isDown = NSEvent.pressedMouseButtons & 1 == 1
        switch tracker.update(buttonDown: isDown, changeCount: pasteboard.changeCount, carriesFiles: { Intake.hasFiles(pasteboard) }) {
        case .began where !shelf.isDraggingOut:
            logger.notice("Drag detected")
            shelf.dragBegan()
        case .ended: shelf.dragEnded()
        default: break
        }
    }
}
