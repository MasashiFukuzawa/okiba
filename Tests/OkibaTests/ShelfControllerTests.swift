import AppKit
import ShelfCore
import Testing
@testable import Okiba

@Suite(.serialized, .timeLimit(.minutes(1))) final class ShelfControllerTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "okiba-tests-\(UUID().uuidString)")
    let shelf: ShelfController
    var view: ShelfView { shelf.panel.shelfView }

    init() async throws {
        try await TestHost.start()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        shelf = ShelfController(store: ShelfStore(root: folder.appending(path: "store")))
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func pasteboard(_ write: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        board.clearContents(); write(board)
        return board
    }
    func files(_ names: [String]) throws -> NSPasteboard {
        let urls = try names.map { name in
            let url = folder.appending(path: name)
            try Data(name.utf8).write(to: url)
            return url as NSURL
        }
        return pasteboard { $0.writeObjects(urls) }
    }
    func settle() async throws { while shelf.isBusy { try await Task.sleep(for: .milliseconds(5)) } }
    func put(_ names: String...) async throws { #expect(try shelf.take(files(names))); try await settle() }
    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    @Test func addsCopiedFilesInOrder() async throws {
        try await put("b.txt", "c.txt", "a.txt")
        #expect(shelf.items.map(\.name) == ["b.txt", "c.txt", "a.txt"])
        #expect(shelf.panel.isVisible)
    }

    @Test func addsCopiedImageAsPNG() async throws {
        let png = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        shelf.shortcutPressed(pasteboard { $0.setData(png, forType: .png) }); try await settle()
        #expect(shelf.items.count == 1 && shelf.items[0].url.pathExtension == "png")
        #expect(try Data(contentsOf: shelf.items[0].url) == png)
    }

    @Test func shortcutAddsNewCopiesAndOtherwiseToggles() async throws {
        let first = try files(["a.txt"])
        shelf.shortcutPressed(first); try await settle()
        #expect(shelf.items.map(\.name) == ["a.txt"] && shelf.panel.isVisible)
        shelf.shortcutPressed(first); #expect(!shelf.panel.isVisible)
        shelf.shortcutPressed(first); #expect(shelf.panel.isVisible && shelf.items.count == 1)

        first.clearContents(); first.writeObjects([folder.appending(path: "a.txt") as NSURL])   // Copied again
        shelf.shortcutPressed(first); try await settle()
        #expect(shelf.items.count == 2 && shelf.panel.isVisible)
    }

    @Test func shortcutTogglesEmptyShelfWhenTextIsCopied() {
        let text = pasteboard { $0.setString("text", forType: .string) }
        shelf.shortcutPressed(text); #expect(shelf.panel.isVisible)
        shelf.shortcutPressed(text); #expect(!shelf.panel.isVisible)
    }

    @Test func shortcutAddsACopiedFileURL() async throws {
        let page = folder.appending(path: "my page 1.html"); try Data("<p>".utf8).write(to: page)
        let board = pasteboard { _ in }
        for text in [page.absoluteString, page.absoluteString + "#top\n"] {
            board.clearContents(); board.setString(text, forType: .string)
            shelf.shortcutPressed(board); try await settle()
        }
        #expect(shelf.items.map(\.name) == ["my page 1.html", "my page 1.html"])
    }

    @Test func shortcutAddsACopiedPath() async throws {
        let note = folder.appending(path: "my note.md"); try Data("#".utf8).write(to: note)
        shelf.shortcutPressed(pasteboard { $0.setString(note.path + "\n", forType: .string) }); try await settle()
        #expect(shelf.items.map(\.name) == ["my note.md"])
        #expect(Intake.localFile(in: "~/my note.md", home: folder.path)?.path == note.path)
    }

    @Test(arguments: ["/", "/tmp", "/help", "~", "~/", "docs/note.md", "https://example.com/page.html", "file://server/share/page.html", "see file:///tmp/page.html"])
    func shortcutIgnoresOtherText(_ text: String) {
        shelf.shortcutPressed(pasteboard { $0.setString(text, forType: .string) })
        #expect(!shelf.isBusy && shelf.items.isEmpty && shelf.panel.isVisible)
    }

    @Test func staysOpenWithReasonWhenAddingFails() async throws {
        let missing = folder.appending(path: "missing.txt") as NSURL
        shelf.take(pasteboard { $0.writeObjects([missing]) }); try await settle()
        #expect(shelf.items.isEmpty && shelf.panel.isVisible)
        #expect(view.status.stringValue != "Drop here")
        shelf.closeIfEmpty(); #expect(shelf.panel.isVisible)
    }

    @Test func deletesOneFileAndClosesAfterTheLast() async throws {
        try await put("a.txt", "b.txt")
        let first = shelf.items[0], second = shelf.items[1]
        view.cell(for: first.id)?.removeButton.performClick(nil)
        #expect(shelf.items == [second] && !exists(first.url) && exists(second.url) && shelf.panel.isVisible)
        view.cell(for: second.id)?.removeButton.performClick(nil)
        #expect(shelf.items.isEmpty && !exists(second.url) && !shelf.panel.isVisible)
        #expect(exists(folder.appending(path: "a.txt")))
    }

    @Test func clearDeletesStoredFilesAndCloses() async throws {
        try await put("a.txt", "b.txt", "c.txt")
        let urls = shelf.items.map(\.url)
        view.clearButton.performClick(nil)
        #expect(!shelf.panel.isVisible && !urls.contains(where: exists))
    }

    @Test func closingKeepsFiles() async throws {
        try await put("a.txt")
        shelf.toggle()
        #expect(!shelf.panel.isVisible && shelf.items.count == 1 && exists(shelf.items[0].url))
    }

    @Test func appearsForDragAndRestoresStateWithoutDrop() async throws {
        shelf.dragBegan(); #expect(shelf.panel.isVisible)
        shelf.settleAfterDrag(); #expect(!shelf.panel.isVisible)

        try await put("a.txt")
        shelf.toggle(); shelf.dragBegan(); shelf.settleAfterDrag()
        #expect(!shelf.panel.isVisible && shelf.items.count == 1)
        shelf.show(); shelf.dragBegan(); shelf.settleAfterDrag()
        #expect(shelf.panel.isVisible)
    }

    @Test func staysOpenWhileDraggingAgain() async throws {
        shelf.dragBegan(); shelf.dragEnded()
        shelf.dragBegan(); shelf.closeIfEmpty()
        try await Task.sleep(for: .milliseconds(700))   // Past the end of the first drag
        #expect(shelf.panel.isVisible)
        shelf.dragEnded(); try await Task.sleep(for: .milliseconds(700))
        #expect(!shelf.panel.isVisible)
    }

    @Test func staysOpenAfterDrop() async throws {
        shelf.dragBegan(); #expect(try shelf.take(files(["a.txt"])))
        shelf.settleAfterDrag(); #expect(shelf.panel.isVisible)
        try await settle(); #expect(shelf.panel.isVisible && shelf.items.count == 1)
    }

    @Test func clickSelectsAndCommandClickAdds() async throws {
        try await put("a.txt", "b.txt", "c.txt"); shelf.show()
        func click(_ index: Int, _ flags: NSEvent.ModifierFlags = []) throws {
            let cell = view.cells[index], point = cell.convert(NSPoint(x: 20, y: 20), to: nil)   // On the icon
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                shelf.panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: 0, windowNumber: shelf.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }
        let ids = shelf.items.map(\.id)
        try click(0); #expect(shelf.selection == [ids[0]])
        try click(1); #expect(shelf.selection == [ids[1]])
        try click(2, .command); #expect(shelf.selection == [ids[1], ids[2]])
    }

    @Test func draggingTakesSelectionOrSingleFile() async throws {
        try await put("a.txt", "b.txt", "c.txt")
        let ids = shelf.items.map(\.id)
        shelf.select(ids[0], adding: false); shelf.select(ids[2], adding: true)
        #expect(shelf.beginDragOut(from: ids[0]).map(\.id) == [ids[0], ids[2]]); shelf.endDragOut([], accepted: false)
        #expect(shelf.beginDragOut(from: ids[1]).map(\.id) == [ids[1]]); shelf.endDragOut([], accepted: false)
    }

    @Test func removesOnlyAcceptedFiles() async throws {
        try await put("a.txt", "b.txt")
        let first = shelf.items[0], second = shelf.items[1]
        shelf.endDragOut(shelf.beginDragOut(from: first.id), accepted: false); #expect(shelf.items.count == 2)
        shelf.endDragOut(shelf.beginDragOut(from: first.id), accepted: true)
        #expect(shelf.items == [second] && exists(first.url) && shelf.panel.isVisible)   // A copy is kept for the receiving app
        shelf.endDragOut(shelf.beginDragOut(from: second.id), accepted: true); #expect(!shelf.panel.isVisible)
    }

    @Test func refusesItsOwnDrag() async throws {
        try await put("a.txt")
        _ = shelf.beginDragOut(from: shelf.items[0].id)
        #expect(try !shelf.accept(files(["x.txt"])))
    }

    @Test(arguments: [1, 6, 26]) func neverOverlapsOrResizes(_ count: Int) async throws {
        shelf.show(); let before = shelf.panel.frame
        #expect(try shelf.take(files((0..<count).map { "\($0).txt" }))); try await settle()
        let frames = view.cells.map(\.frame)
        for (index, frame) in frames.enumerated() { #expect(!frames[(index + 1)...].contains { $0.intersects(frame) }) }
        #expect(shelf.panel.frame == before && before.height > before.width)
        if count <= 6 { #expect(frames.allSatisfy { view.scroll.documentVisibleRect.contains($0) }) }
    }

    @Test func restoresFilesAfterRelaunch() async throws {
        try await put("a.txt")
        let next = ShelfController(store: shelf.store); next.reload()
        #expect(next.items.map(\.name) == ["a.txt"] && next.panel.isVisible)
    }
}

@Suite struct ShortcutTests {
    func key(_ code: UInt16, _ character: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
    }
    @Test func requiresModifierKey() throws {
        #expect(try KeyCombo(key(9, "v", [.option])) == .standard)
        #expect(try KeyCombo(key(9, "v", [])) == nil)
        #expect(try KeyCombo(key(9, "V", [.shift])) == nil)
    }
    @Test func ignoresTextDrags() {
        let board = NSPasteboard.withUniqueName(); board.clearContents(); board.setString("text", forType: .string)
        #expect(!Intake.hasFiles(board))
    }
}
