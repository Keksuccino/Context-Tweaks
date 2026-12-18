import AppKit
import UniformTypeIdentifiers

/// Builds Context Tweaks' entries in Finder's context menus.
///
/// Every entry only appears where it can do something: Extract To only for
/// archives, Paste Cut Items only while a cut is pending, and so on. Work the
/// sandboxed extension can't do goes to the app through AppRequester.
final class ContextMenuBuilder {
    private enum Transfer {
        case copy, move, extract

        var action: AppRequest.Action {
            switch self {
            case .copy: return .copy
            case .move: return .move
            case .extract: return .extract
            }
        }

        var title: String {
            switch self {
            case .copy: return localized("menu_copy_to")
            case .move: return localized("menu_move_to")
            case .extract: return localized("menu_extract_to")
            }
        }

        var symbol: String {
            switch self {
            case .copy: return "doc.on.doc"
            case .move: return "arrow.forward.folder"
            case .extract: return "archivebox"
            }
        }
    }

    private struct Selection {
        let containsVolume: Bool
        let allFolders: Bool
        let allFiles: Bool
        let allArchives: Bool

        init(_ urls: [URL]) {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isVolumeKey, .isRegularFileKey]
            let values = urls.map { try? $0.resourceValues(forKeys: keys) }
            containsVolume = values.contains { $0?.isVolume == true }
            allFolders = values.allSatisfy { $0?.isDirectory == true && $0?.isPackage != true }
            allFiles = values.allSatisfy { $0?.isRegularFile == true }
            allArchives = allFiles && urls.allSatisfy { ArchiveFormat(url: $0) != nil }
        }
    }

    private let registry = MenuActionRegistry()
    private let itemAction: Selector
    private var cachedEditor: (date: Date, editor: PreferredEditor?)?
    private var symbolColor = NSColor.labelColor

    /// - Parameter itemAction: The FinderSync method that Finder calls for every item.
    init(itemAction: Selector) {
        self.itemAction = itemAction
    }

    func performItem(withTag tag: Int) -> Bool {
        registry.perform(tag: tag)
    }

    // MARK: - Menus

    /// The menu for the empty area of a folder window or the desktop.
    func folderMenu(for folder: URL) -> NSMenu {
        updateSymbolColor()
        var items = [newSubmenu(in: folder)]
        items += pasteItems(into: folder, revealsResults: true)
        if let editor = preferredEditor() {
            items.append(openInEditorItem(editor, for: [folder]))
        }
        items.append(actionItem(localized("menu_refresh"), symbol: "arrow.clockwise") {
            var request = AppRequest(action: .refresh)
            request.items = [folder]
            AppRequester.send(request)
        })
        items.append(copyPathItem(for: [folder]))
        return menu(items)
    }

    /// The menu for selected items.
    func selectionMenu(for urls: [URL]) -> NSMenu {
        updateSymbolColor()
        let selection = Selection(urls)
        var items: [NSMenuItem] = []

        // Volumes can't be cut, copied or moved as a whole.
        if !selection.containsVolume {
            items.append(actionItem(localized("menu_cut"), symbol: "scissors") {
                if !CutClipboard.cut(urls) {
                    NSSound.beep()
                }
            })
            if urls.count == 1, selection.allFolders {
                items += pasteItems(into: urls[0], revealsResults: false)
            }

            let destinations = DestinationCatalog.load()
            items.append(destinationSubmenu(.copy, for: urls, from: destinations))
            items.append(destinationSubmenu(.move, for: urls, from: destinations))
            if selection.allArchives {
                items.append(destinationSubmenu(.extract, for: urls, from: destinations))
            }

            let favorites = Set(destinations.favorites.map(\.path))
            if selection.allFolders, !urls.allSatisfy({ favorites.contains($0.path) }) {
                items.append(actionItem(localized("menu_add_to_sidebar"), symbol: "sidebar.left") {
                    var request = AppRequest(action: .addToSidebar)
                    request.items = urls
                    AppRequester.send(request)
                })
            }
        }

        items.append(openFilesItem(for: urls))
        if let editor = preferredEditor() {
            items.append(openInEditorItem(editor, for: urls))
        }
        if selection.allFiles {
            items.append(actionItem(localized("menu_copy_checksum"), symbol: "number") {
                var request = AppRequest(action: .copyChecksums)
                request.items = urls
                AppRequester.send(request)
            })
        }
        items.append(copyPathItem(for: urls))
        return menu(items)
    }

    /// The menu for items in Finder's sidebar, such as drives.
    func sidebarMenu(for urls: [URL]) -> NSMenu {
        updateSymbolColor()
        return menu([openFilesItem(for: urls), copyPathItem(for: urls)])
    }

    // MARK: - Entries

    private func newSubmenu(in folder: URL) -> NSMenuItem {
        // A folder first, then the file types, like Windows' New menu.
        var entries = [newItemEntry(.folder, in: folder), .separator()]
        entries += NewItemKind.fileKinds.map { newItemEntry($0, in: folder) }

        let templates = TemplateLibrary.templates()
        if !templates.isEmpty {
            entries.append(.separator())
            entries += templates.map { template in
                actionItem(template.title, image: icon(forFile: template.url)) {
                    var request = AppRequest(action: .newFromTemplate)
                    request.items = [template.url]
                    request.destination = folder
                    AppRequester.send(request)
                }
            }
        }

        entries.append(.separator())
        entries.append(actionItem(localized("menu_open_templates_folder"), symbol: "folder") {
            AppRequester.send(AppRequest(action: .openTemplatesFolder))
        })

        return submenuItem(localized("menu_new"), symbol: "doc.badge.plus", entries: entries)
    }

    private func newItemEntry(_ kind: NewItemKind, in folder: URL) -> NSMenuItem {
        actionItem(kind.menuTitle, image: icon(for: kind.contentType)) {
            var request = AppRequest(action: .newItem)
            request.itemKind = kind
            request.destination = folder
            AppRequester.send(request)
        }
    }

    private func pasteItems(into folder: URL, revealsResults: Bool) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let cut = CutClipboard.pending()

        if let cut,
           cut.items.contains(where: { $0.deletingLastPathComponent().path != folder.path }),
           !cut.items.contains(where: { folder.path == $0.path || folder.path.hasPrefix($0.path + "/") }) {
            let title = localized(cut.items.count == 1 ? "menu_paste_cut_item" : "menu_paste_cut_items")
            items.append(actionItem(title, symbol: "document.on.clipboard") {
                var request = AppRequest(action: .pasteCutItems)
                request.items = cut.items
                request.destination = folder
                request.pasteboardChangeCount = cut.changeCount
                request.revealsResults = revealsResults
                AppRequester.send(request)
            })
        }

        if cut != nil || CutClipboard.holdsFiles {
            items.append(actionItem(localized("menu_paste_as_alias"), symbol: "arrowshape.turn.up.right") {
                // Without a pending cut, the app reads the copied files itself.
                var request = AppRequest(action: .pasteAliases)
                request.items = cut?.items ?? []
                request.destination = folder
                request.revealsResults = revealsResults
                AppRequester.send(request)
            })
        }

        return items
    }

    private func destinationSubmenu(
        _ transfer: Transfer,
        for urls: [URL],
        from destinations: DestinationCatalog.Sections
    ) -> NSMenuItem {
        let parents = Set(urls.map { $0.deletingLastPathComponent().path })
        var groups: [[URL]] = []
        if transfer == .extract, parents.count == 1, let parent = urls.first?.deletingLastPathComponent() {
            groups.append([parent])
        }
        groups.append(destinations.favorites + destinations.recents)
        groups.append(destinations.volumes)

        func accepts(_ destination: URL) -> Bool {
            guard transfer != .extract else {
                return true
            }
            // Copying or moving items into the folder they are in does nothing,
            // and a folder can't go into itself.
            return parents != [destination.path]
                && !urls.contains { destination.path == $0.path || destination.path.hasPrefix($0.path + "/") }
        }

        var listed = Set<String>()
        var entries: [NSMenuItem] = []
        for group in groups {
            let folders = group.filter { accepts($0) && listed.insert($0.path).inserted }
            guard !folders.isEmpty else {
                continue
            }
            if !entries.isEmpty {
                entries.append(.separator())
            }
            entries += folders.map { folder in
                actionItem(displayName(of: folder), image: icon(forFile: folder)) {
                    var request = AppRequest(action: transfer.action)
                    request.items = urls
                    request.destination = folder
                    AppRequester.send(request)
                }
            }
        }

        if !entries.isEmpty {
            entries.append(.separator())
        }
        entries.append(actionItem(localized("menu_choose_folder"), symbol: "ellipsis.circle") {
            var request = AppRequest(action: transfer.action)
            request.items = urls
            request.choosesDestination = true
            AppRequester.send(request)
        })

        return submenuItem(transfer.title, symbol: transfer.symbol, entries: entries)
    }

    private func openFilesItem(for urls: [URL]) -> NSMenuItem {
        actionItem(localized("menu_whats_using"), symbol: "lock.open") {
            var request = AppRequest(action: .showOpenFiles)
            request.items = urls
            AppRequester.send(request)
        }
    }

    private func openInEditorItem(_ editor: PreferredEditor, for urls: [URL]) -> NSMenuItem {
        actionItem(localized("menu_open_in_editor", editor.name), image: icon(forFile: editor.url)) {
            var request = AppRequest(action: .openInEditor)
            request.items = urls
            request.editorBundleIdentifier = editor.bundleIdentifier
            AppRequester.send(request)
        }
    }

    private func copyPathItem(for urls: [URL]) -> NSMenuItem {
        actionItem(localized("copy_path_to_clipboard"), symbol: "link") {
            let paths = urls.map(\.path)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if !pasteboard.setString(paths.joined(separator: "\n"), forType: .string) {
                NSSound.beep()
            }
        }
    }

    // MARK: - Building Blocks

    private func menu(_ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: "")
        items.forEach(menu.addItem)
        return menu
    }

    private func actionItem(
        _ title: String,
        symbol: String? = nil,
        image: NSImage? = nil,
        perform: @escaping () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: itemAction, keyEquivalent: "")
        item.tag = registry.register(perform)
        item.image = image ?? symbol.flatMap(symbolImage)
        return item
    }

    private func submenuItem(_ title: String, symbol: String, entries: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = symbolImage(symbol)
        item.submenu = menu(entries)
        return item
    }

    /// Finder draws extension menu images exactly as they are and ignores the
    /// template flag, so a plain symbol would stay black in a dark menu. Each
    /// symbol therefore gets the menu text color of the current appearance
    /// baked in, the way Finder's own symbols look.
    private func symbolImage(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [symbolColor]))
    }

    /// Resolves the menu text color for the system appearance, which can
    /// change between menus.
    private func updateSymbolColor() {
        let appearance = NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)
        var color = NSColor.labelColor
        appearance?.performAsCurrentDrawingAppearance {
            color = NSColor.labelColor.usingColorSpace(.sRGB) ?? .labelColor
        }
        symbolColor = color
    }

    private func icon(forFile url: URL) -> NSImage {
        sized(NSWorkspace.shared.icon(forFile: url.path))
    }

    private func icon(for type: UTType) -> NSImage {
        sized(NSWorkspace.shared.icon(for: type))
    }

    private func sized(_ image: NSImage) -> NSImage {
        let copy = image.copy() as? NSImage ?? image
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    /// Looking the editor up costs a LaunchServices query, so the answer is
    /// reused for a while instead of being fetched for every menu.
    private func preferredEditor() -> PreferredEditor? {
        if let cachedEditor, Date().timeIntervalSince(cachedEditor.date) < 30 {
            return cachedEditor.editor
        }
        let editor = PreferredEditor.installed()
        cachedEditor = (Date(), editor)
        return editor
    }
}


