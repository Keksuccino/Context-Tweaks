import AppKit

/// Keeps track of the items of the last Cut command.
///
/// Cut puts the items on the general pasteboard like Finder's Copy does, so
/// Finder's own Move Item Here (Option-Command-V) moves them too. The cut stays
/// pending only while the pasteboard still holds what Cut put there: copying
/// anything else ends it, like on Windows. Comparing change counts avoids
/// reading the pasteboard, which macOS can guard with a paste prompt.
enum CutClipboard {
    struct Cut {
        let items: [URL]
        let changeCount: Int
    }

    private static let itemsKey = "CutItems"
    private static let changeCountKey = "CutChangeCount"

    static func cut(_ urls: [URL]) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else {
            return false
        }

        let defaults = UserDefaults.standard
        defaults.set(urls.map(\.path), forKey: itemsKey)
        defaults.set(pasteboard.changeCount, forKey: changeCountKey)
        return true
    }

    static func pending() -> Cut? {
        let defaults = UserDefaults.standard
        guard let paths = defaults.stringArray(forKey: itemsKey),
              defaults.object(forKey: changeCountKey) != nil else {
            return nil
        }

        let changeCount = defaults.integer(forKey: changeCountKey)
        guard changeCount == NSPasteboard.general.changeCount else {
            return nil
        }

        // Items that are gone were pasted already or removed in the meantime.
        let items = paths
            .map { URL(fileURLWithPath: $0).standardizedFileURL }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        return items.isEmpty ? nil : Cut(items: items, changeCount: changeCount)
    }

    /// Whether the pasteboard holds files, from Cut or from Finder's Copy.
    /// This only checks the types and never reads the contents, so it can't
    /// trigger macOS's paste prompt.
    static var holdsFiles: Bool {
        NSPasteboard.general.types?.contains(.fileURL) ?? false
    }
}
