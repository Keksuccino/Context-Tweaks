import Foundation

/// Archives that Extract To can unpack with the tools macOS ships.
enum ArchiveFormat {
    /// Extracted with ditto, which also restores the Mac metadata that Finder
    /// stores in a zip's __MACOSX folder.
    case zip
    /// Extracted with bsdtar (/usr/bin/tar), which reads tar, 7z and rar.
    case other

    private static let compoundExtensions = ["tar.gz", "tar.bz2", "tar.xz"]
    private static let otherExtensions: Set<String> = ["tar", "tgz", "tbz", "tbz2", "txz", "7z", "rar"]

    init?(url: URL) {
        let name = url.lastPathComponent.lowercased()
        let pathExtension = url.pathExtension.lowercased()

        if pathExtension == "zip" {
            self = .zip
        } else if Self.otherExtensions.contains(pathExtension)
                    || Self.compoundExtensions.contains(where: { name.hasSuffix("." + $0) }) {
            self = .other
        } else {
            return nil
        }
    }

    /// The archive's name without its archive extensions, such as "Photos"
    /// for "Photos.tar.gz".
    static func baseName(of url: URL) -> String {
        let name = url.lastPathComponent
        let lowercasedName = name.lowercased()
        if let compound = compoundExtensions.first(where: { lowercasedName.hasSuffix("." + $0) }) {
            return String(name.dropLast(compound.count + 1))
        }
        return url.deletingPathExtension().lastPathComponent
    }
}
