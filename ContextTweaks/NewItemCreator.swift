import AppKit

/// Creates new folders and files from the built-in types and the user's
/// templates, and aliases for Paste as Alias.
enum NewItemCreator {
    static func createItem(_ kind: NewItemKind, in folder: URL) throws -> URL {
        let name = kind.pathExtension.map { "\(kind.baseName).\($0)" } ?? kind.baseName
        let contents = kind.initialContents()

        for number in 1...10_000 {
            let url = folder.appendingPathComponent(
                FileNaming.numberedName(name, number: number, splitsExtension: kind != .folder)
            )

            // mkdir and O_EXCL make "is this name free" and "take it" one
            // step, so two quick clicks can't end up with the same item.
            if kind == .folder {
                if mkdir(url.path, 0o777) == 0 {
                    return url
                }
            } else {
                let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
                if descriptor >= 0 {
                    defer { close(descriptor) }
                    let written = contents.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
                    guard written == contents.count else {
                        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    }
                    return url
                }
            }
            guard errno == EEXIST else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        throw POSIXError(.EEXIST)
    }

    static func copyTemplate(_ template: URL, into folder: URL) throws -> URL {
        let splitsExtension = FileNaming.splitsExtension(of: template)
        // COPYFILE_CLONE copies instantly on APFS and implies COPYFILE_EXCL,
        // so an existing item is never overwritten.
        let flags = copyfile_flags_t(COPYFILE_CLONE | COPYFILE_RECURSIVE)

        for number in 1...10_000 {
            let name = FileNaming.numberedName(template.lastPathComponent, number: number, splitsExtension: splitsExtension)
            let url = folder.appendingPathComponent(name)
            if copyfile(template.path, url.path, nil, flags) == 0 {
                // The copy is a new item, so it shouldn't keep the template's dates.
                let now = Date()
                try? FileManager.default.setAttributes([.creationDate: now, .modificationDate: now], ofItemAtPath: url.path)
                return url
            }
            guard errno == EEXIST else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        throw POSIXError(.EEXIST)
    }

    /// Makes Finder aliases of `items` in `folder`, named like Finder's Make
    /// Alias names them. Stops at the first item that fails.
    static func makeAliases(to items: [URL], in folder: URL) -> (created: [URL], failure: (item: URL, error: Error)?) {
        var created: [URL] = []
        for item in items {
            do {
                let bookmark = try item.bookmarkData(
                    options: .suitableForBookmarkFile,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                let name = localized("alias_name", item.lastPathComponent)
                let url = FileNaming.availableURL(for: name, in: folder, splitsExtension: false)
                try URL.writeBookmarkData(bookmark, to: url)
                created.append(url)
            } catch {
                return (created, (item, error))
            }
        }
        return (created, nil)
    }
}
