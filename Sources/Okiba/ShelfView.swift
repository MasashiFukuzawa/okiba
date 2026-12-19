import AppKit
import ShelfCore

protocol ShelfViewDelegate: AnyObject {
    var isDraggingOut: Bool { get }
    func select(_ id: ShelfItem.ID, adding: Bool)
    func remove(_ ids: Set<ShelfItem.ID>)
    func removeAll()
    func beginDragOut(from id: ShelfItem.ID) -> [ShelfItem]
    func endDragOut(_ dragged: [ShelfItem], accepted: Bool)
    func accept(_ pasteboard: NSPasteboard) -> Bool
}

/// The shelf at the bottom right. It never takes focus from the active app.
final class ShelfPanel: NSPanel {
    let shelfView = ShelfView(frame: NSRect(origin: .zero, size: ShelfView.size))

    init() {
        super.init(contentRect: shelfView.frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        contentView = shelfView
        setAccessibilityLabel("Shelf")
    }

    func appear() {
        if !isVisible { moveToCorner() }
        orderFrontRegardless()
    }

    /// Uses the screen that contains the pointer.
    func moveToCorner() {
        let mouse = NSEvent.mouseLocation
        guard let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? .main)?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: area.maxX - frame.width - 16, y: area.minY + 16))
    }
}

final class ShelfView: NSView {
    static let size = NSSize(width: 180, height: 360), row: CGFloat = 46
    private static let header: CGFloat = 36, margin: CGFloat = 8

    weak var delegate: (any ShelfViewDelegate)?
    private(set) var cells: [ItemView] = []
    let status = NSTextField(wrappingLabelWithString: "")
    let clearButton = PillButton("clear", help: "Delete all")
    let scroll = NSScrollView()
    private let list = FlippedView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.borderWidth = 1.5

        status.alignment = .center
        clearButton.frame = NSRect(x: frame.width - 58, y: frame.height - 28, width: 50, height: 20)
        clearButton.onPress = { [weak self] in self?.delegate?.removeAll() }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = list
        for view in [scroll, status, clearButton] { addSubview(view) }
        registerForDraggedTypes(Intake.types)
    }
    required init?(coder: NSCoder) { fatalError("Not used") }

    /// Also called when switching between light and dark mode.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    func update(items: [ShelfItem], selection: Set<ShelfItem.ID>, status text: String) {
        status.stringValue = text
        status.font = items.isEmpty ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 11)
        status.textColor = items.isEmpty ? .labelColor : .secondaryLabelColor
        status.toolTip = text
        clearButton.isHidden = items.isEmpty
        // Centered when empty, otherwise at the bottom.
        let width = bounds.width - Self.margin * 2, body = bounds.height - Self.header
        let height = text.isEmpty ? 0 : min(84, status.sizeThatFits(NSSize(width: width, height: body)).height)
        let bottom = items.isEmpty ? (body - height) / 2 : Self.margin
        status.frame = NSRect(x: Self.margin, y: bottom, width: width, height: height)
        let listBottom = height + Self.margin * (text.isEmpty ? 1 : 2)
        scroll.frame = NSRect(x: Self.margin, y: listBottom, width: width, height: body - listBottom)

        let existing = Dictionary(uniqueKeysWithValues: cells.map { ($0.item.id, $0) })
        let updated = items.map { existing[$0.id] ?? ItemView(item: $0, shelf: self) }
        for cell in cells where !updated.contains(cell) { cell.removeFromSuperview() }
        cells = updated
        for (index, cell) in cells.enumerated() {
            if cell.superview == nil { list.addSubview(cell) }
            cell.isSelected = selection.contains(cell.item.id)
            cell.frame = NSRect(x: 0, y: CGFloat(index) * Self.row, width: width, height: Self.row)
        }
        list.frame = NSRect(x: 0, y: 0, width: width, height: max(scroll.frame.height, CGFloat(items.count) * Self.row))
    }

    func cell(for id: ShelfItem.ID) -> ItemView? { cells.first { $0.item.id == id } }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { delegate?.isDraggingOut == true ? [] : .copy }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { delegate?.accept(sender.draggingPasteboard) ?? false }
}

/// One file on the shelf. Click to select, ⌘-click to add to the selection, drag to hand over.
final class ItemView: NSView, NSDraggingSource {
    let item: ShelfItem
    let removeButton = PillButton("×", help: "Delete")
    var isSelected = false { didSet { layer?.backgroundColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor : nil } }
    private weak var shelf: ShelfView?
    private let icon = NSImageView()
    private var pressed: NSEvent?
    private var dragged: [ShelfItem] = []

    init(item: ShelfItem, shelf: ShelfView) {
        (self.item, self.shelf) = (item, shelf)
        super.init(frame: NSRect(x: 0, y: 0, width: ShelfView.size.width - 16, height: ShelfView.row))
        wantsLayer = true
        layer?.cornerRadius = 8
        icon.image = Self.picture(of: item.url)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame = NSRect(x: 5, y: 7, width: 32, height: 32)
        icon.unregisterDraggedTypes()
        let name = NSTextField(wrappingLabelWithString: item.name)
        name.font = .systemFont(ofSize: 10)
        name.maximumNumberOfLines = 2
        name.lineBreakMode = .byCharWrapping
        name.cell?.truncatesLastVisibleLine = true
        name.isSelectable = false
        let height = min(28, name.sizeThatFits(NSSize(width: 94, height: 100)).height)
        name.frame = NSRect(x: 42, y: (ShelfView.row - height) / 2, width: 94, height: height)
        removeButton.frame = NSRect(x: 141, y: 14, width: 18, height: 18)
        removeButton.setAccessibilityLabel("Delete \(item.name)")
        removeButton.onPress = { [weak self] in self?.shelf?.delegate?.remove([item.id]) }
        for view in [icon, name, removeButton] { addSubview(view) }
        toolTip = item.name
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(item.name)
    }
    required init?(coder: NSCoder) { fatalError("Not used") }

    /// A thumbnail for images, the file icon for everything else.
    private static func picture(of url: URL) -> NSImage {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 128] as CFDictionary
        if let file = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(file, 0, options) {
            return NSImage(cgImage: image, size: .zero)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    // Make the name and icon draggable too.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit == nil || hit === removeButton ? hit : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { pressed = event }
    override func mouseUp(with event: NSEvent) {
        if pressed != nil { shelf?.delegate?.select(item.id, adding: event.modifierFlags.contains(.command)) }
        pressed = nil
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed, let shelf, let delegate = shelf.delegate else { return }
        guard hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 3 else { return }
        pressed = nil
        dragged = delegate.beginDragOut(from: item.id)
        let items = dragged.map { item in
            let dragging = NSDraggingItem(pasteboardWriter: item.url as NSURL), cell = shelf.cell(for: item.id) ?? self
            dragging.setDraggingFrame(convert(cell.icon.frame, from: cell), contents: cell.icon.image)
            return dragging
        }
        beginDraggingSession(with: items, event: start, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        shelf?.delegate?.endDragOut(dragged, accepted: !operation.isEmpty)
        dragged = []
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

final class PillButton: NSButton {
    var onPress: () -> Void = {}

    init(_ title: String, help: String) {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.systemGray.withAlphaComponent(0.45).cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: 11, weight: .bold)])
        toolTip = help
        setAccessibilityLabel(help)
        target = self
        action = #selector(fire)
    }
    required init?(coder: NSCoder) { fatalError("Not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func fire() { onPress() }
}
