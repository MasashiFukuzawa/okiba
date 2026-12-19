import AppKit
import ShelfCore

/// The shelf's contents, and the rules for adding and removing them.
final class ShelfController {
    let store: ShelfStore
    let panel = ShelfPanel()
    private var view: ShelfView { panel.shelfView }

    private(set) var items: [ShelfItem] = []
    private(set) var selection: Set<ShelfItem.ID> = []
    private(set) var isDraggingOut = false
    var isBusy: Bool { importing > 0 || !awaitedPromises.isEmpty }

    private var importing = 0
    private var awaitedPromises: Set<UUID> = []
    private let promiseQueue = OperationQueue()
    /// State before the drag, restored if nothing is dropped.
    private var beforeDrag: (wasHidden: Bool, count: Int)?
    private var isDraggingIn = false
    private var pendingSettle: DispatchWorkItem?
    private var message: String?
    /// The last clipboard seen, so the same copy is not added twice.
    private var takenCount: Int?
    private var messageTimer: Timer?

    init(store: ShelfStore) {
        self.store = store
        view.delegate = self
        refresh()
    }

    func reload() {
        items = store.all()
        refresh()
        if !items.isEmpty { show() }
    }

    // MARK: Display

    func show(message: String? = nil) {
        if let message { setMessage(message) }
        panel.appear()
    }

    /// Closing keeps the files.
    func toggle() { if panel.isVisible { panel.orderOut(nil) } else { show() } }

    func returnToCorner() { if panel.isVisible { panel.moveToCorner() } }

    func closeIfEmpty() {
        if items.isEmpty, !isBusy, !isDraggingIn, message == nil { panel.orderOut(nil) }
    }

    /// Shows a message for 4 seconds, then closes the shelf if it is empty.
    private func setMessage(_ text: String) {
        message = text
        messageTimer?.invalidate()
        messageTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.message = nil; self?.refresh(); self?.closeIfEmpty() }
        }
        refresh()
    }

    private func refresh() {
        let status = if let message { message }
            else if isBusy { "Adding…" }
            else if items.isEmpty { "Drop here" }
            else { "" }
        view.update(items: items, selection: selection, status: status)
    }

    // MARK: Drags from other apps

    func dragBegan() {
        isDraggingIn = true
        // When dragging again right away, keep the state from before the first drag.
        pendingSettle?.cancel()
        pendingSettle = nil
        if beforeDrag == nil { beforeDrag = (!panel.isVisible, items.count) }
        show()
    }

    func dragEnded() {
        // The drop can arrive after the mouse button is released.
        isDraggingIn = false
        let settle = DispatchWorkItem { self.settleAfterDrag() }
        pendingSettle = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: settle)
    }

    func settleAfterDrag() {
        isDraggingIn = false
        pendingSettle = nil
        guard let before = beforeDrag, !isBusy else { beforeDrag = nil; return }
        beforeDrag = nil
        if before.wasHidden, items.count == before.count, message == nil { panel.orderOut(nil) }
        closeIfEmpty()
    }

    // MARK: Adding

    /// Adds newly copied files. If there are none, opens or closes the shelf.
    func shortcutPressed(_ pasteboard: NSPasteboard = .general) {
        let isNew = pasteboard.changeCount != takenCount
        takenCount = pasteboard.changeCount
        if isNew, take(pasteboard) { show() } else { toggle() }
    }

    @discardableResult func take(_ pasteboard: NSPasteboard) -> Bool {
        let store = store
        switch Intake(pasteboard) {
        case .files(let urls): add(urls.map { url in { try store.add(copying: url) } })
        case .promises(let promises): receive(promises)
        case .image(let data):
            let name = "Image \(Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", timeZone: .current, calendar: .current))).png"
            add([{ try store.add(data, named: name) }])
        case nil: return false
        }
        return true
    }

    private func receive(_ promises: [NSFilePromiseReceiver]) {
        let folder: URL
        do { folder = try store.makeIncomingFolder() } catch { return fail(error) }
        let store = store
        for promise in promises {
            let ticket = UUID()
            awaitedPromises.insert(ticket)
            let received: @Sendable (URL, (any Error)?) -> Void = { url, error in
                Task { @MainActor in
                    self.awaitedPromises.remove(ticket)
                    if let error { self.fail(error) } else { self.add([{ try store.add(takingOver: url) }]) }
                }
            }
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promiseQueue, reader: received)
        }
        refresh()
    }

    /// Runs in the background, since large files and permission prompts take time.
    /// Files are added one at a time to keep their order.
    private func add(_ works: [@Sendable () throws -> ShelfItem]) {
        importing += works.count
        refresh()
        Task {
            for work in works {
                let result = await Task.detached { Result { try work() } }.value
                importing -= 1
                switch result {
                case .success(let item):
                    items.append(item)
                    logger.notice("Added")
                    refresh()
                    panel.appear()
                case .failure(let error): fail(error)
                }
            }
        }
    }

    private func fail(_ error: any Error) {
        let code = (error as NSError).code
        logger.error("Adding failed: \((error as NSError).domain, privacy: .public) \(code)")
        let denied = (error as? CocoaError)?.code == .fileReadNoPermission
        show(message: denied ? "No permission to read this. Allow it in System Settings > Files & Folders." : error.localizedDescription)
    }
}

// MARK: - User actions

extension ShelfController: ShelfViewDelegate {
    func select(_ id: ShelfItem.ID, adding: Bool) {
        if adding { selection.formSymmetricDifference([id]) } else { selection = [id] }
        refresh()
    }

    func remove(_ ids: Set<ShelfItem.ID>) {
        for item in items where ids.contains(item.id) {
            do {
                try store.remove(item)
                items.removeAll { $0 == item }
            } catch { setMessage("Couldn’t delete: \(error.localizedDescription)") }
        }
        selection.subtract(ids)
        refresh()
        closeIfEmpty()
    }

    func removeAll() { remove(Set(items.map(\.id))) }

    /// Dragging a selected item takes the whole selection. Dragging any other item takes just that one.
    func beginDragOut(from id: ShelfItem.ID) -> [ShelfItem] {
        isDraggingOut = true
        return selection.contains(id) ? items.filter { selection.contains($0.id) } : items.filter { $0.id == id }
    }

    func endDragOut(_ dragged: [ShelfItem], accepted: Bool) {
        isDraggingOut = false
        guard accepted else { return }
        for item in dragged {
            do { try store.handOver(item) } catch { logger.error("Keeping a copy failed: \((error as NSError).code)") }
        }
        let ids = Set(dragged.map(\.id))
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        logger.notice("Handed over: \(dragged.count)")
        refresh()
        closeIfEmpty()
    }

    func accept(_ pasteboard: NSPasteboard) -> Bool { !isDraggingOut && take(pasteboard) }
}
