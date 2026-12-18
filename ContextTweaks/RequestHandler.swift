import AppKit
import OSLog

/// Runs the requests that the Finder extension sends.
enum RequestHandler {
    private static let logger = Logger(subsystem: "com.timsc.ContextTweaks", category: "Requests")

    static func handle(_ url: URL) {
        guard let request = AppRequest(url: url) else {
            logger.error("Ignored a request without a valid key or action")
            return
        }
        logger.notice("Handling a \(request.action.rawValue, privacy: .public) request for \(request.items.count) item(s)")

        switch request.action {
        case .newFile:
            guard let folder = request.destination, let kind = request.fileKind else {
                return
            }
            createItem(in: folder) { try NewItemCreator.createFile(kind, in: folder) }

        case .newFromTemplate:
            guard let folder = request.destination,
                  let template = request.items.first,
                  TemplateLibrary.contains(template) else {
                return
            }
            createItem(in: folder) { try NewItemCreator.copyTemplate(template, into: folder) }

        case .openTemplatesFolder:
            do {
                try SharedPaths.ensureTemplatesDirectory()
                NSWorkspace.shared.open(SharedPaths.templatesURL)
            } catch {
                AlertPresenter.showError(localized("error_templates_folder"), error: error)
            }

        case .pasteCutItems:
            guard let folder = request.destination, !request.items.isEmpty else {
                return
            }
            FileTransfer.start(.move, items: request.items, to: folder) { outcome in
                guard !outcome.transferred.isEmpty else {
                    return
                }
                // Like on Windows, a cut is used up once all of it is pasted.
                // Items that didn't move stay pending, so the paste can be
                // tried again. Only clear the pasteboard if it still holds
                // what Cut put there.
                let allMoved = request.items.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }
                if allMoved, let changeCount = request.pasteboardChangeCount, NSPasteboard.general.changeCount == changeCount {
                    NSPasteboard.general.clearContents()
                }
                if request.revealsResults {
                    NSWorkspace.shared.activateFileViewerSelecting(outcome.transferred)
                }
            }

        case .pasteAliases:
            guard let folder = request.destination else {
                return
            }
            pasteAliases(of: request.items.isEmpty ? copiedFiles() : request.items, into: folder, revealsResults: request.revealsResults)

        case .copy, .move:
            let mode: FileTransfer.Mode = request.action == .copy ? .copy : .move
            withDestination(of: request) { folder in
                FileTransfer.start(mode, items: request.items, to: folder)
            }

        case .extract:
            withDestination(of: request) { folder in
                ArchiveExtractor.extract(request.items, to: folder)
            }

        case .refresh:
            // Tells Finder the folder changed, so it reads it again.
            request.items.forEach { NSWorkspace.shared.noteFileSystemChanged($0.path) }

        case .addToSidebar:
            do {
                try SidebarFavorites.add(request.items)
            } catch {
                AlertPresenter.showError(localized("error_sidebar", request.items.first?.lastPathComponent ?? ""), error: error)
            }

        case .updateSidebarFavorites:
            SidebarFavorites.saveForExtension()

        case .showOpenFiles:
            guard !request.items.isEmpty else {
                return
            }
            OpenFilesWindowController.show(for: request.items)

        case .openInEditor:
            guard let editor = request.editorBundleIdentifier.flatMap(PreferredEditor.resolve), !request.items.isEmpty else {
                return
            }
            openInEditor(request.items, editor: editor)

        case .copyChecksums:
            guard !request.items.isEmpty else {
                return
            }
            ChecksumCopier.copySHA256(of: request.items)
        }
    }

    private static func createItem(in folder: URL, _ create: () throws -> URL) {
        do {
            RenameStarter.revealAndRename(try create())
        } catch {
            AlertPresenter.showError(localized("error_create", displayName(of: folder)), error: error)
        }
    }

    /// Runs `perform` with the request's destination, after asking for one if
    /// the user picked Choose Folder.
    private static func withDestination(of request: AppRequest, perform: @escaping (URL) -> Void) {
        guard !request.items.isEmpty else {
            return
        }
        guard request.choosesDestination else {
            if let destination = request.destination {
                perform(destination)
            }
            return
        }

        let (prompt, oneKey, manyKey): (String, String, String)
        switch request.action {
        case .copy: (prompt, oneKey, manyKey) = (localized("picker_copy"), "picker_copy_message_one", "picker_copy_message_many")
        case .move: (prompt, oneKey, manyKey) = (localized("picker_move"), "picker_move_message_one", "picker_move_message_many")
        default: (prompt, oneKey, manyKey) = (localized("picker_extract"), "picker_extract_message_one", "picker_extract_message_many")
        }
        let message = request.items.count == 1 ? localized(oneKey, request.items[0].lastPathComponent) : localized(manyKey)
        DestinationPicker.choose(prompt: prompt, message: message, completion: perform)
    }

    /// The files on the pasteboard, from Finder's Copy. Reading them can make
    /// macOS ask once whether Context Tweaks may paste from Finder.
    private static func copiedFiles() -> [URL] {
        let objects = NSPasteboard.general.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        return (objects as? [URL]) ?? []
    }

    private static func pasteAliases(of items: [URL], into folder: URL, revealsResults: Bool) {
        guard !items.isEmpty else {
            AlertPresenter.showError(localized("error_no_copied_files"))
            return
        }

        let result = NewItemCreator.makeAliases(to: items, in: folder)
        if revealsResults, !result.created.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(result.created)
        }
        if let failure = result.failure {
            AlertPresenter.showError(localized("error_alias", failure.item.lastPathComponent), error: failure.error)
        }
    }

    private static func openInEditor(_ items: [URL], editor: PreferredEditor) {
        AppLifetime.begin()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(items, withApplicationAt: editor.url, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    AlertPresenter.showError(localized("error_open_in_editor", editor.name), error: error)
                }
                AppLifetime.end()
            }
        }
    }
}
