import CoreServices
import Foundation

/// Reads and extends the Favorites section of Finder's sidebar, and saves it
/// for the extension (see SidebarFavoritesList).
///
/// The LSSharedFileList API is deprecated, but it is still the only way to do
/// this, and it still works for unsandboxed apps.
enum SidebarFavorites {
    private enum SidebarError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            localized("error_sidebar_unavailable")
        }
    }

    private typealias InsertFunction = @convention(c) (
        UnsafeRawPointer, // list
        UnsafeRawPointer, // insert after this item
        UnsafeRawPointer?, // display name
        UnsafeRawPointer?, // icon
        UnsafeRawPointer, // URL
        UnsafeRawPointer?, // properties to set
        UnsafeRawPointer? // properties to clear
    ) -> UnsafeRawPointer?

    /// Saves the current favorites for the extension's destination menus.
    static func saveForExtension() {
        guard let list = favoritesList() else {
            return
        }

        var seed: UInt32 = 0
        let items = (LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem]) ?? []
        let resolveFlags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)

        let folders = items.compactMap { item -> URL? in
            let isHidden = LSSharedFileListItemCopyProperty(item, kLSSharedFileListItemHidden.takeUnretainedValue())?
                .takeRetainedValue() as? Bool
            guard isHidden != true,
                  let url = LSSharedFileListItemCopyResolvedURL(item, resolveFlags, nil)?.takeRetainedValue() as URL?,
                  url.isFileURL,
                  (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                return nil
            }
            return url.standardizedFileURL
        }
        SidebarFavoritesList.save(folders)
    }

    static func add(_ folders: [URL]) throws {
        guard let list = favoritesList() else {
            throw SidebarError.unavailable
        }
        for folder in folders {
            try insertAtEnd(folder, into: list)
        }
        saveForExtension()
    }

    private static func favoritesList() -> LSSharedFileList? {
        LSSharedFileListCreate(nil, kLSSharedFileListFavoriteItems.takeUnretainedValue(), nil)?.takeRetainedValue()
    }

    /// kLSSharedFileListItemLast is a marker value (0x2), not a real object.
    /// Passing it to the Swift import of LSSharedFileListInsertItemURL makes
    /// Swift retain it, which crashes. Calling the C function through a raw
    /// pointer passes the marker through untouched.
    private static func insertAtEnd(_ folder: URL, into list: LSSharedFileList) throws {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "LSSharedFileListInsertItemURL") else {
            throw SidebarError.unavailable
        }
        let insert = unsafeBitCast(symbol, to: InsertFunction.self)
        let folderURL = folder as CFURL
        let inserted = withExtendedLifetime(folderURL) {
            insert(
                Unmanaged.passUnretained(list).toOpaque(),
                UnsafeRawPointer(kLSSharedFileListItemLast.toOpaque()),
                nil,
                nil,
                Unmanaged.passUnretained(folderURL).toOpaque(),
                nil,
                nil
            )
        }
        guard let inserted else {
            throw SidebarError.unavailable
        }
        // The function returns a retained item that nobody else releases.
        Unmanaged<LSSharedFileListItem>.fromOpaque(inserted).release()
    }
}
