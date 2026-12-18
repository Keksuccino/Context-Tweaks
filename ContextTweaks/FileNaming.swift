import Foundation

/// Finds free names the way Finder's Keep Both does: "Report.pdf",
/// "Report 2.pdf", "Report 3.pdf" and so on.
enum FileNaming {
    /// The name for the `number`th try. Folders keep dots in their names
    /// intact, so "v1.2" becomes "v1.2 2" and not "v1 2.2".
    static func numberedName(_ name: String, number: Int, splitsExtension: Bool) -> String {
        guard number > 1 else {
            return name
        }

        let url = URL(fileURLWithPath: name)
        let pathExtension = splitsExtension ? url.pathExtension : ""
        guard !pathExtension.isEmpty else {
            return "\(name) \(number)"
        }
        return "\(url.deletingPathExtension().lastPathComponent) \(number).\(pathExtension)"
    }

    /// The first numbered variant of `name` that doesn't exist in `folder`.
    static func availableURL(for name: String, in folder: URL, splitsExtension: Bool) -> URL {
        var number = 1
        while true {
            let candidate = folder.appendingPathComponent(numberedName(name, number: number, splitsExtension: splitsExtension))
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            number += 1
        }
    }

    /// Whether names of `url` keep their extension apart when numbered: true
    /// for files and packages such as apps, false for plain folders.
    static func splitsExtension(of url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory != true || values?.isPackage == true
    }
}

extension URL {
    /// The path with every symbolic link resolved, the way the kernel reports
    /// paths (for example in lsof or for open files). Foundation's own
    /// resolvingSymlinksInPath turns /private/tmp back into /tmp, so it can't
    /// be compared with those.
    var kernelPath: String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        return realpath(path, &buffer) != nil ? String(cString: buffer) : path
    }
}
