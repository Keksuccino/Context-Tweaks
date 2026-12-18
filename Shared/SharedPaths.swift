import Foundation

/// Locations that the app and the Finder extension both use.
///
/// They sit in the user's real Application Support folder, outside both sandbox
/// containers. The sandboxed extension reaches them only through the
/// home-relative temporary exception in ContextTweaksFinderExtension.entitlements,
/// so the folder name there must stay in sync with the one here.
enum SharedPaths {
    /// The user's real home folder. Inside the extension's sandbox,
    /// NSHomeDirectory() and FileManager point into its container instead.
    static let homeURL: URL = {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()

    static let supportURL = homeURL.appendingPathComponent(
        "Library/Application Support/Context Tweaks",
        isDirectory: true
    )
    static let templatesURL = supportURL.appendingPathComponent("Templates", isDirectory: true)
    static let requestKeyURL = supportURL.appendingPathComponent(".request-key", isDirectory: false)
    static let recentDestinationsURL = supportURL.appendingPathComponent(
        "Recent Destinations.plist",
        isDirectory: false
    )
    static let sidebarFavoritesURL = supportURL.appendingPathComponent(
        "Sidebar Favorites.plist",
        isDirectory: false
    )

    static func ensureSupportDirectory() throws {
        try FileManager.default.createDirectory(
            at: supportURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    static func ensureTemplatesDirectory() throws {
        try ensureSupportDirectory()
        try FileManager.default.createDirectory(at: templatesURL, withIntermediateDirectories: true)
    }
}
