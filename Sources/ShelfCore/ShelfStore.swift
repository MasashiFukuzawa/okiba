import Foundation

public struct ShelfItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let url: URL
    public var name: String { url.lastPathComponent }
}

/// Stores the shelf's files. The folder layout is the only state, so an interruption can't leave it inconsistent.
///
///     incoming/<UUID>/…      being added; discarded at launch
///     items/<UUID>/<name>     on the shelf
///     items/<UUID>.handed    handed over; its modification date is when
public struct ShelfStore: Sendable {
    public static let keepHandedOver: TimeInterval = 24 * 60 * 60

    private let items: URL
    private let incoming: URL
    private let availability: FileAvailability

    public init(root: URL, availability: FileAvailability = .system) {
        items = root.appending(path: "items")
        incoming = root.appending(path: "incoming")
        self.availability = availability
    }

    // MARK: Adding

    /// Adds a copy and leaves the original untouched.
    public func add(copying source: URL) throws -> ShelfItem {
        let original = try availability.readableFile(at: source)
        return try place(named: source.lastPathComponent) { try FileManager.default.copyItem(at: original, to: $0) }
    }

    /// Adds a temporary file of our own, then deletes it whether or not adding succeeds.
    public func add(takingOver file: URL) throws -> ShelfItem {
        defer { try? FileManager.default.removeItem(at: file) }
        return try add(copying: file)
    }

    public func add(_ data: Data, named name: String) throws -> ShelfItem {
        try place(named: name) { try data.write(to: $0) }
    }

    /// A place for other apps to write files into.
    public func makeIncomingFolder() throws -> URL {
        let folder = incoming.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Moved into place only when complete, so a partial file never appears on the shelf.
    private func place(named name: String, write: (URL) throws -> Void) throws -> ShelfItem {
        let folder = try makeIncomingFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(folder.appending(path: name))
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        let id = UUID()
        try FileManager.default.moveItem(at: folder, to: self.folder(of: id))
        return ShelfItem(id: id, url: self.folder(of: id).appending(path: name))
    }

    // MARK: Listing and deleting

    /// Oldest first.
    public func all() -> [ShelfItem] {
        contents(of: items, keys: [.creationDateKey])
            .compactMap { folder -> (Date, ShelfItem)? in
                guard let id = UUID(uuidString: folder.lastPathComponent), !exists(mark(of: id)),
                      let file = contents(of: folder).first else { return nil }
                let added = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
                return (added ?? .distantPast, ShelfItem(id: id, url: self.folder(of: id).appending(path: file.lastPathComponent)))
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
    }

    public func remove(_ item: ShelfItem) throws {
        try FileManager.default.removeItem(at: folder(of: item.id))
    }

    // MARK: Kept copies

    /// The receiving app may read the file later, so a copy is kept for a while.
    public func handOver(_ item: ShelfItem, at date: Date = .now) throws {
        try Data().write(to: mark(of: item.id))
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: mark(of: item.id).path)
    }

    public var handedOverCount: Int { marks().count }

    public func removeHandedOver(olderThan age: TimeInterval = keepHandedOver, now: Date = .now) throws {
        for mark in marks() {
            let handed = try mark.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
            guard now.timeIntervalSince(handed) >= age else { continue }
            let folder = mark.deletingPathExtension()
            if exists(folder) { try FileManager.default.removeItem(at: folder) }
            try FileManager.default.removeItem(at: mark)
        }
    }

    /// Call at launch to discard files that were only partly added.
    public func discardUnfinished() throws {
        if exists(incoming) { try FileManager.default.removeItem(at: incoming) }
    }

    // MARK: Helpers

    private func folder(of id: UUID) -> URL { items.appending(path: id.uuidString) }
    private func mark(of id: UUID) -> URL { items.appending(path: id.uuidString + ".handed") }
    private func marks() -> [URL] {
        contents(of: items, keys: [.contentModificationDateKey]).filter {
            $0.pathExtension == "handed" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil
        }
    }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private func contents(of folder: URL, keys: [URLResourceKey] = []) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
    }
}
