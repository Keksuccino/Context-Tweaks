import AppKit
import UniformTypeIdentifiers

/// The file types that New ▸ creates without a template.
enum NewFileKind: String, CaseIterable {
    case empty
    case plainText = "text"
    case markdown
    case richText = "rtf"

    var menuTitle: String {
        switch self {
        case .empty: return localized("menu_new_empty_file")
        case .plainText: return localized("menu_new_text_document")
        case .markdown: return localized("menu_new_markdown_document")
        case .richText: return localized("menu_new_rich_text_document")
        }
    }

    /// The name of the new file, without its extension.
    var baseName: String {
        switch self {
        case .empty: return localized("new_file")
        case .plainText: return localized("name_new_text_document")
        case .markdown: return localized("name_new_markdown_document")
        case .richText: return localized("name_new_rich_text_document")
        }
    }

    var pathExtension: String? {
        switch self {
        case .empty: return nil
        case .plainText: return "txt"
        case .markdown: return "md"
        case .richText: return "rtf"
        }
    }

    var contentType: UTType {
        switch self {
        case .empty: return .data
        case .plainText: return .plainText
        case .markdown: return UTType("net.daringfireball.markdown") ?? .plainText
        case .richText: return .rtf
        }
    }

    func initialContents() -> Data {
        guard self == .richText else {
            return Data()
        }

        // An empty file isn't valid RTF, and TextEdit refuses to open one.
        let document = try? NSAttributedString(string: "").data(
            from: NSRange(location: 0, length: 0),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        return document ?? Data("{\\rtf1}".utf8)
    }
}
