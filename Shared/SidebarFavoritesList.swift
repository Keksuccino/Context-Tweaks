import Foundation

/// The folders in the Favorites section of Finder's sidebar, as the app last
/// saw them.
///
/// macOS only hands the sidebar's contents to unsandboxed apps, through
/// LSSharedFileList; even the files behind it are off limits without Full
/// Disk Access. So the app saves the list here whenever it runs, and the
/// sandboxed extension reads this copy.
enum SidebarFavoritesList {
    static func load() -> (folders: [URL], age: TimeInterval)? {
        let url = SharedPaths.sidebarFavoritesURL
        guard let data = try? Data(contentsOf: url),
              let paths = try? PropertyListDecoder().decode([String].self, from: data) else {
            return nil
        }

        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let age = modified.map { Date().timeIntervalSince($0) } ?? .infinity
        return (paths.map { URL(fileURLWithPath: $0, isDirectory: true) }, age)
    }

    static func save(_ folders: [URL]) {
        guard let data = try? PropertyListEncoder().encode(folders.map(\.path)) else {
            return
        }
        try? SharedPaths.ensureSupportDirectory()
        try? data.write(to: SharedPaths.sidebarFavoritesURL, options: .atomic)
    }
}
