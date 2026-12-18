import Foundation

/// A job that the Finder extension hands to the app.
///
/// The extension is sandboxed and can't change files outside its container,
/// so it sends every file operation to the unsandboxed app as a
/// contexttweaks:// URL. The URL also carries the RequestKey, and the app
/// ignores requests without the right one.
struct AppRequest {
    enum Action: String {
        case newFile = "new-file"
        case newFromTemplate = "new-from-template"
        case openTemplatesFolder = "open-templates"
        case pasteCutItems = "paste-cut"
        case pasteAliases = "paste-alias"
        case copy
        case move
        case extract
        case refresh
        case addToSidebar = "add-to-sidebar"
        case updateSidebarFavorites = "update-favorites"
        case showOpenFiles = "open-files"
        case openInEditor = "open-in-editor"
        case copyChecksums = "checksum"
    }

    static let scheme = "contexttweaks"

    private enum Field {
        static let key = "key"
        static let item = "item"
        static let destination = "destination"
        static let choosesDestination = "choose"
        static let fileKind = "kind"
        static let editor = "editor"
        static let pasteboardChangeCount = "change-count"
        static let revealsResults = "reveal"
    }

    var action: Action
    /// The items the action works on: sources, a template, or the folder to refresh.
    var items: [URL] = []
    /// The folder that receives new or transferred items.
    var destination: URL?
    /// Asks the user for the destination instead of using `destination`.
    var choosesDestination = false
    var fileKind: NewFileKind?
    var editorBundleIdentifier: String?
    /// The pasteboard change count after Cut. The app clears the pasteboard
    /// after a paste only if nobody has copied something else since then.
    var pasteboardChangeCount: Int?
    /// Selects the pasted items in Finder afterwards. Only for pastes into the
    /// folder the user is looking at; pasting onto a folder's icon shouldn't
    /// open that folder.
    var revealsResults = false

    init(action: Action) {
        self.action = action
    }

    func url(key: String) -> URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = action.rawValue

        var queryItems = [URLQueryItem(name: Field.key, value: key)]
        queryItems += items.map { URLQueryItem(name: Field.item, value: $0.path) }
        if let destination {
            queryItems.append(URLQueryItem(name: Field.destination, value: destination.path))
        }
        if choosesDestination {
            queryItems.append(URLQueryItem(name: Field.choosesDestination, value: "1"))
        }
        if let fileKind {
            queryItems.append(URLQueryItem(name: Field.fileKind, value: fileKind.rawValue))
        }
        if let editorBundleIdentifier {
            queryItems.append(URLQueryItem(name: Field.editor, value: editorBundleIdentifier))
        }
        if let pasteboardChangeCount {
            queryItems.append(URLQueryItem(name: Field.pasteboardChangeCount, value: String(pasteboardChangeCount)))
        }
        if revealsResults {
            queryItems.append(URLQueryItem(name: Field.revealsResults, value: "1"))
        }

        components.queryItems = queryItems
        return components.url
    }

    /// Reads a request URL. Returns nil for malformed URLs and for URLs that
    /// don't carry the request key.
    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let actionName = url.host?.lowercased(),
              let action = Action(rawValue: actionName),
              let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              RequestKey.matches(queryItems.first(where: { $0.name == Field.key })?.value) else {
            return nil
        }

        func value(_ name: String) -> String? {
            queryItems.first(where: { $0.name == name })?.value
        }

        func fileURL(_ path: String?) -> URL? {
            guard let path, path.hasPrefix("/") else {
                return nil
            }
            return URL(fileURLWithPath: path).standardizedFileURL
        }

        self.action = action
        items = queryItems.filter { $0.name == Field.item }.compactMap { fileURL($0.value) }
        destination = fileURL(value(Field.destination))
        choosesDestination = value(Field.choosesDestination) == "1"
        fileKind = value(Field.fileKind).flatMap(NewFileKind.init(rawValue:))
        editorBundleIdentifier = value(Field.editor)
        pasteboardChangeCount = value(Field.pasteboardChangeCount).flatMap(Int.init)
        revealsResults = value(Field.revealsResults) == "1"
    }
}
