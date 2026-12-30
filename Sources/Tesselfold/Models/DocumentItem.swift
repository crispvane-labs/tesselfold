import Foundation

public enum DocumentFormat: String, Codable, CaseIterable, Sendable {
    case markdown
    case plainText
    case wordDocx
    case applePages
    case richText
    case html
    case pdf
    case other

    public static func detect(from url: URL) -> DocumentFormat {
        switch url.pathExtension.lowercased() {
        case "md", "markdown", "mdown":
            return .markdown
        case "txt", "text":
            return .plainText
        case "docx":
            return .wordDocx
        case "pages":
            return .applePages
        case "rtf", "rtfd":
            return .richText
        case "html", "htm":
            return .html
        case "pdf":
            return .pdf
        default:
            return .other
        }
    }

    public var badgeLabel: String {
        switch self {
        case .markdown: return "MD"
        case .plainText: return "TXT"
        case .wordDocx: return "DOCX"
        case .applePages: return "PAGES"
        case .richText: return "RTF"
        case .html: return "HTML"
        case .pdf: return "PDF"
        case .other: return "FILE"
        }
    }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown Note"
        case .plainText: return "Plain Text"
        case .wordDocx: return "Microsoft Word (.docx)"
        case .applePages: return "Apple Pages (.pages)"
        case .richText: return "Rich Text (.rtf)"
        case .html: return "HTML / Exported Doc"
        case .pdf: return "PDF Document"
        case .other: return "Document"
        }
    }

    public var supportsNativeTextEditing: Bool {
        switch self {
        case .markdown, .plainText, .richText, .wordDocx:
            return true
        case .applePages, .html, .pdf, .other:
            return false
        }
    }
}

public struct DocumentItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let relativePath: String
    public let format: DocumentFormat
    public let fileSizeBytes: Int64
    public let modifiedDate: Date
    public let extractedText: String
    public let wordCount: Int
    public let tags: [String]
    public let wikiLinks: [String]
    public let contentSHA256: String

    public var titleWithoutExtension: String {
        (fileName as NSString).deletingPathExtension
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}
