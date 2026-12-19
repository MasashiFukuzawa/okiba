import Foundation
import ShelfCore
import Testing

@Suite final class ShelfStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "shelf-tests-\(UUID().uuidString)")
    lazy var root = folder.appending(path: "store")
    lazy var store = ShelfStore(root: root)

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func file(_ path: String, _ text: String = "contents") throws -> URL {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }
    func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    /// Number of files left on disk, not counting markers
    func filesOnDisk() -> Int {
        let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL] ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && $0.pathExtension != "handed" }.count
    }

    @Test func survivesDeletingTheOriginal() throws {
        let source = try file("quote.txt")
        let item = try store.add(copying: source)
        try FileManager.default.removeItem(at: source)
        #expect(text(item.url) == "contents")
    }

    @Test func keepsNamesOfFilesWithTheSameName() throws {
        let a = try store.add(copying: file("a/report.txt", "first")), b = try store.add(copying: file("b/report.txt", "second"))
        #expect([a.name, b.name] == ["report.txt", "report.txt"])
        #expect([text(a.url), text(b.url)] == ["first", "second"])
    }

    @Test func addsFolderWithContents() throws {
        _ = try file("docs/inner/memo.txt")
        let item = try store.add(copying: folder.appending(path: "docs"))
        #expect(text(item.url.appending(path: "inner/memo.txt")) == "contents")
    }

    @Test func followsSymbolicLinks() throws {
        let source = try file("target.txt"), link = folder.appending(path: "link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let item = try store.add(copying: link)
        try FileManager.default.removeItem(at: source)
        #expect(text(item.url) == "contents")
    }

    @Test func keepsOrderAfterRelaunch() throws {
        let names = ["1.txt", "2.txt", "3.txt"]
        for name in names { _ = try store.add(copying: file(name)) }
        #expect(ShelfStore(root: root).all().map(\.name) == names)
    }

    @Test func deletingRemovesTheCopyButNotTheOriginal() throws {
        let source = try file("delete.txt"), item = try store.add(copying: source)
        try store.remove(item)
        #expect(store.all().isEmpty && filesOnDisk() == 0)
        #expect(text(source) == "contents")
    }

    @Test func keepsHandedOverFilesFor24Hours() throws {
        let item = try store.add(copying: file("handover.txt")), now = Date.now
        try store.handOver(item, at: now)
        #expect(store.all().isEmpty && store.handedOverCount == 1)
        try store.removeHandedOver(now: now.addingTimeInterval(23 * 3600))
        #expect(text(item.url) == "contents")
        try store.removeHandedOver(now: now.addingTimeInterval(24 * 3600))
        #expect(filesOnDisk() == 0 && store.handedOverCount == 0)
    }

    @Test func deletingKeptCopiesLeavesTheShelfAlone() throws {
        let kept = try store.add(copying: file("keep.txt"))
        try store.handOver(store.add(copying: file("handover.txt")))
        try store.removeHandedOver(olderThan: 0)
        #expect(store.all() == [kept] && filesOnDisk() == 1)
    }

    @Test func leavesNoTemporaryFiles() throws {
        let incoming = try store.makeIncomingFolder().appending(path: "attachment.png")
        try Data("image".utf8).write(to: incoming)
        _ = try store.add(takingOver: incoming)
        #expect(filesOnDisk() == 1)

        let refusing = ShelfStore(root: root, availability: FileAvailability(isOnLocalVolume: { _ in false }, isDownloaded: { _ in true }))
        let another = try store.makeIncomingFolder().appending(path: "attachment2.png")
        try Data("image".utf8).write(to: another)
        #expect(throws: FileRefusal.self) { try refusing.add(takingOver: another) }
        #expect(filesOnDisk() == 1)
    }

    @Test func discardsUnfinishedFiles() throws {
        try Data("partial".utf8).write(to: store.makeIncomingFolder().appending(path: "partial.txt"))
        #expect(store.all().isEmpty)
        try store.discardUnfinished()
        #expect(filesOnDisk() == 0)
    }

    @Test func refusesNetworkFiles() throws {
        let store = ShelfStore(root: root, availability: FileAvailability(isOnLocalVolume: { _ in false }, isDownloaded: { _ in true }))
        let source = try file("shared.txt")
        #expect(throws: FileRefusal.notOnThisMac("shared.txt")) { try store.add(copying: source) }
        #expect(filesOnDisk() == 0)
    }

    @Test func refusesCloudFilesEvenInsideFolders() throws {
        let store = ShelfStore(root: root, availability: FileAvailability(isOnLocalVolume: { _ in true }, isDownloaded: { $0.lastPathComponent != "cloud.txt" }))
        _ = try file("docs/local.txt"); _ = try file("docs/inner/cloud.txt")
        #expect(throws: FileRefusal.notDownloaded("cloud.txt")) { try store.add(copying: self.folder.appending(path: "docs")) }
        #expect(filesOnDisk() == 0)
    }
}

@Suite struct DragTrackerTests {
    @Test func reportsStartAndEndOnce() {
        var tracker = DragTracker(changeCount: 5)
        #expect(tracker.update(buttonDown: true, changeCount: 5) { true } == nil)
        #expect(tracker.update(buttonDown: true, changeCount: 6) { true } == .began)
        #expect(tracker.update(buttonDown: true, changeCount: 6) { true } == nil)
        #expect(tracker.update(buttonDown: false, changeCount: 6) { true } == .ended)
        #expect(tracker.update(buttonDown: false, changeCount: 6) { true } == nil)
    }
    @Test func reportsConsecutiveDrags() {
        var tracker = DragTracker(changeCount: 0)
        _ = tracker.update(buttonDown: true, changeCount: 1) { true }; _ = tracker.update(buttonDown: false, changeCount: 1) { true }
        #expect(tracker.update(buttonDown: true, changeCount: 2) { true } == .began)
    }
    @Test func ignoresDragsThatDoNotChangeThePasteboard() {
        var tracker = DragTracker(changeCount: 3)
        #expect(tracker.update(buttonDown: true, changeCount: 3) { true } == nil)
        #expect(tracker.update(buttonDown: false, changeCount: 3) { true } == nil)
    }
    @Test func ignoresTextDrags() {
        var tracker = DragTracker(changeCount: 0)
        #expect(tracker.update(buttonDown: true, changeCount: 1) { false } == nil)
        #expect(tracker.update(buttonDown: false, changeCount: 1) { false } == nil)
    }
    @Test func waitsForLateContents() {
        var tracker = DragTracker(changeCount: 0)
        #expect(tracker.update(buttonDown: true, changeCount: 1) { false } == nil)
        #expect(tracker.update(buttonDown: true, changeCount: 1) { true } == .began)
    }
}
