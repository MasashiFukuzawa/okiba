import AppKit
import ShelfCore
import os

/// Activity log. File names are never recorded.
let logger = Logger(subsystem: "io.github.masashifukuzawa.okiba", category: "shelf")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = ShelfStore(root: .applicationSupportDirectory.appending(path: "Shelf"))
    private lazy var shelf = ShelfController(store: store)
    private lazy var watcher = DragWatcher(shelf: shelf)
    private let hotKey = HotKey()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let toggleItem = NSMenuItem(title: "", action: #selector(toggleShelf), keyEquivalent: "")
    private let copiesItem = NSMenuItem(title: "", action: #selector(removeCopies), keyEquivalent: "")
    private let shortcutItem = NSMenuItem(title: "", action: #selector(changeShortcut), keyEquivalent: "")
    private var recorder: ShortcutWindow?
    private var activity: (any NSObjectProtocol)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second instance would show a second shelf.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0 != .current }
        if !others.isEmpty { exit(0) }

        // Keep App Nap from slowing down drag detection in the background.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for drags")
        do {
            try store.discardUnfinished()
            try store.removeHandedOver()
        } catch { logger.error("Cleanup at launch failed: \((error as NSError).code)") }
        buildMenu()
        shelf.reload()
        watcher.start()
        hotKey.action = { [weak self] in self?.shelf.shortcutPressed() }
        if !hotKey.register(.saved) { shelf.show(message: "\(KeyCombo.saved.label) is unavailable. Change it in the menu.") }
        Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [store] _ in try? store.removeHandedOver() }
        logger.notice("Launched")
    }

    private func buildMenu() {
        statusItem.button?.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "Okiba")
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        for item in [
            toggleItem, shortcutItem, copiesItem, .separator(),
            NSMenuItem(title: "Quit Okiba", action: #selector(quit), keyEquivalent: ""),
        ] {
            item.target = self
            menu.addItem(item)
        }
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleItem.title = shelf.panel.isVisible ? "Close" : "Open"
        let count = store.handedOverCount
        copiesItem.title = "Delete Kept Copies (\(count))"
        copiesItem.isHidden = count == 0
        shortcutItem.title = "Shortcut: \(KeyCombo.saved.label)"
    }

    @objc private func toggleShelf() {
        watcher.restart()
        shelf.toggle()
    }

    @objc private func removeCopies() {
        do { try store.removeHandedOver(olderThan: 0) } catch { shelf.show(message: error.localizedDescription) }
    }

    @objc private func changeShortcut() {
        hotKey.unregister()   // Released so the current shortcut can be pressed again.
        let window = ShortcutWindow { [weak self] combo in
            guard let self else { return nil }
            guard let combo else { _ = hotKey.register(.saved); recorder = nil; return nil }
            guard hotKey.register(combo) else { return "\(combo.label) is unavailable" }
            KeyCombo.saved = combo
            recorder = nil
            return nil
        }
        recorder = window
        window.open()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
