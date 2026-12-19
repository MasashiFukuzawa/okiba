import AppKit

/// What the shelf can take from a pasteboard.
enum Intake {
    case files([URL])
    /// The source app writes the file only after the drop, as Slack does with attachments.
    case promises([NSFilePromiseReceiver])
    case image(Data)

    private static let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    static let types: [NSPasteboard.PasteboardType] = [.fileURL] + promiseTypes + [.png, .tiff]

    /// Checks the types only, without reading the contents.
    static func hasFiles(_ pasteboard: NSPasteboard) -> Bool {
        !Set(pasteboard.types ?? []).isDisjoint(with: types)
    }

    init?(_ pasteboard: NSPasteboard) {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            self = .files(urls)
        } else if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            self = .promises(promises)
        } else if let png = pasteboard.data(forType: .png) {
            self = .image(png)
        } else if let tiff = pasteboard.data(forType: .tiff), let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            self = .image(png)
        } else if let url = Self.fileURL(in: pasteboard.string(forType: .string)) {
            self = .files([url])
        } else {
            return nil
        }
    }

    /// A local file URL copied as text, such as from a browser's address bar.
    private static func fileURL(in text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), let url = URL(string: text), url.isFileURL,
              ["", "localhost"].contains(url.host() ?? "") else { return nil }
        return URL(filePath: url.path(percentEncoded: false))   // Drops any #fragment or ?query
    }
}
