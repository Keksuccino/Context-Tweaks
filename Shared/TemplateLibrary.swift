import Foundation

/// The user's own templates for New ▸: every item in the Templates folder.
enum TemplateLibrary {
    struct Template {
        let url: URL
        let title: String
    }

    static func templates() -> [Template] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: SharedPaths.templatesURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        // Titles leave the extension out, like the built-in types do. Templates
        // that differ only in their extension keep it, so they stay apart.
        let baseNames = sorted.map { $0.deletingPathExtension().lastPathComponent }
        return sorted.enumerated().map { index, url in
            let baseName = baseNames[index]
            let isUnique = baseNames.filter { $0 == baseName }.count == 1
            return Template(url: url, title: isUnique ? baseName : url.lastPathComponent)
        }
    }

    /// Whether `url` is a template, and not some other item a request names.
    static func contains(_ url: URL) -> Bool {
        url.standardizedFileURL.deletingLastPathComponent().path
            == SharedPaths.templatesURL.standardizedFileURL.path
    }
}
