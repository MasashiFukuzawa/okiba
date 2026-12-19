import AppKit
import ShelfCore

FileAvailability.turnOffAutomaticDownloads()

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
