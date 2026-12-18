import Foundation

/// The folders that Copy To, Move To and Extract To offer: Finder's sidebar
/// favorites, recently chosen folders and the writable drives.
enum DestinationCatalog {
    struct Sections {
        let favorites: [URL]
        let recents: [URL]
        let volumes: [URL]
    }

    /// After this long, the saved sidebar favorites count as outdated.
    private static let favoritesMaxAge: TimeInterval = 5 * 60
    private static let refreshInterval: TimeInterval = 60
    private static let lock = NSLock()
    private static var lastRefreshRequest = Date.distantPast

    static func load() -> Sections {
        Sections(favorites: sidebarFavorites(), recents: RecentDestinations.load(), volumes: writableVolumes())
    }

    /// The sidebar favorites the app saved last (see SidebarFavoritesList).
    ///
    /// The app saves them every time it runs. If they are older than a few
    /// minutes, the user may have changed the sidebar since, so the app is
    /// asked in the background to save them again, for the next menu.
    static func sidebarFavorites() -> [URL] {
        let saved = SidebarFavoritesList.load()
        if saved.map({ $0.age > favoritesMaxAge }) ?? true {
            requestRefresh()
        }
        return (saved?.folders ?? []).filter(isExistingFolder)
    }

    /// Asks for fresh favorites when Finder loads the extension, so the first
    /// menu after a login or an update already lists them.
    static func refreshSidebarFavoritesIfOutdated() {
        if SidebarFavoritesList.load().map({ $0.age > favoritesMaxAge }) ?? true {
            requestRefresh()
        }
    }

    private static func requestRefresh() {
        lock.lock()
        let isDue = Date().timeIntervalSince(lastRefreshRequest) > refreshInterval
        if isDue {
            lastRefreshRequest = Date()
        }
        lock.unlock()

        if isDue {
            AppRequester.send(AppRequest(action: .updateSidebarFavorites))
        }
    }

    private static func writableVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsBrowsableKey, .volumeIsReadOnlyKey, .volumeIsRootFileSystemKey]
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        return volumes.filter { volume in
            guard let values = try? volume.resourceValues(forKeys: Set(keys)) else {
                return false
            }
            return values.volumeIsBrowsable == true
                && values.volumeIsReadOnly != true
                && values.volumeIsRootFileSystem != true
        }
    }

    private static func isExistingFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
