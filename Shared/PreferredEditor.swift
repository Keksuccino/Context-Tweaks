import AppKit

/// The code or text editor that "Open in …" uses: the first installed one of a
/// list of popular editors, in the order below.
struct PreferredEditor {
    private static let candidates = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.vscodium",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "dev.zed.Zed",
        "dev.zed.Zed-Preview",
        "com.sublimetext.4",
        "com.sublimetext.3",
        "com.panic.Nova",
        "com.barebones.bbedit",
        "com.coteditor.CotEditor",
        "com.macromates.TextMate",
    ]

    let bundleIdentifier: String
    let url: URL

    var name: String {
        let name = displayName(of: url)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    static func installed() -> PreferredEditor? {
        for bundleIdentifier in candidates {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                return PreferredEditor(bundleIdentifier: bundleIdentifier, url: url)
            }
        }
        return nil
    }

    /// Resolves an editor the extension picked. Only editors from the list are
    /// accepted, so a request can't open files in an arbitrary app.
    static func resolve(bundleIdentifier: String) -> PreferredEditor? {
        guard candidates.contains(bundleIdentifier),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        return PreferredEditor(bundleIdentifier: bundleIdentifier, url: url)
    }
}
