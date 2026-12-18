import Foundation

/// Folders the user recently picked with Choose Folder. Copy To, Move To and
/// Extract To list them, so a folder chosen once is one click away next time.
enum RecentDestinations {
    private static let limit = 4

    static func load() -> [URL] {
        guard let data = try? Data(contentsOf: SharedPaths.recentDestinationsURL),
              let paths = try? PropertyListDecoder().decode([String].self, from: data) else {
            return []
        }

        return paths
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter(isExistingFolder)
    }

    static func remember(_ folder: URL) {
        let folder = folder.standardizedFileURL
        let paths = ([folder] + load().filter { $0.standardizedFileURL != folder })
            .prefix(limit)
            .map(\.path)

        guard let data = try? PropertyListEncoder().encode(Array(paths)) else {
            return
        }
        try? SharedPaths.ensureSupportDirectory()
        try? data.write(to: SharedPaths.recentDestinationsURL, options: .atomic)
    }

    private static func isExistingFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
