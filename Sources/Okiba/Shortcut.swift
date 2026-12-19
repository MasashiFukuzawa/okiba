import AppKit
import Carbon

/// A global keyboard shortcut.
struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    static let standard = KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey), label: "⌥V")

    static var saved: KeyCombo {
        get { UserDefaults.standard.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) } ?? .standard }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "shortcut") }
    }

    init(keyCode: UInt32, modifiers: UInt32, label: String) {
        (self.keyCode, self.modifiers, self.label) = (keyCode, modifiers, label)
    }

    /// Requires ⌘, ⌥ or ⌃. Without one, the shortcut would block normal typing.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.command, .option, .control]),
              let key = event.characters(byApplyingModifiers: [])?.uppercased(), let first = key.unicodeScalars.first else { return nil }
        let parts: [(NSEvent.ModifierFlags, Int, String)] = [(.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")]
        let used = parts.filter { flags.contains($0.0) }
        let names: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        let isPrintable = first.value > 0x20 && !(0xF700...0xF8FF).contains(first.value) && first.value != 0x7F
        guard let name = names[Int(event.keyCode)] ?? (isPrintable ? key : nil) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(used.reduce(0) { $0 | $1.1 }), label: used.map(\.2).joined() + name)
    }
}

/// Works in every app and needs no extra permission.
final class HotKey {
    var action: () -> Void = {}
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let address = UInt(bitPattern: context)
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue().action() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ combo: KeyCombo) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: 0x4F4B_4942, id: 1)
        return RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}

/// A small window that records a new shortcut.
final class ShortcutWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let label = NSTextField(wrappingLabelWithString: "Press a new shortcut")
    /// Receives the shortcut, or nil if cancelled. Returns the reason if it can't be used.
    private let decide: (KeyCombo?) -> String?
    private var isDone = false

    init(decide: @escaping (KeyCombo?) -> String?) {
        self.decide = decide
        let catcher = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 340, height: 110))
        window = NSWindow(contentRect: catcher.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Shortcut"
        window.isReleasedWhenClosed = false
        window.contentView = catcher
        window.delegate = self
        label.alignment = .center
        label.frame = NSRect(x: 16, y: 24, width: 308, height: 60)
        catcher.addSubview(label)
        catcher.onKey = { [weak self] in self?.pressed($0) }
    }

    func open() {
        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(window.contentView)
    }

    private func pressed(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { return window.close() }
        guard let combo = KeyCombo(event) else { label.stringValue = "Include ⌘, ⌥ or ⌃"; return }
        if let problem = decide(combo) { label.stringValue = problem } else { isDone = true; window.close() }
    }

    func windowWillClose(_ notification: Notification) {
        if !isDone { isDone = true; _ = decide(nil) }
    }
}

private final class KeyCatcher: NSView {
    var onKey: (NSEvent) -> Void = { _ in }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { onKey(event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { onKey(event); return true }
}
