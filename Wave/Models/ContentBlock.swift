import Foundation

/// Represents a structured content block extracted from article HTML
/// Used for rich text rendering in ReaderView with proper formatting
nonisolated enum ContentBlock: Identifiable, Codable, Equatable, Sendable {
    case paragraph(AttributedString)
    case heading(level: Int, text: AttributedString)  // h1-h6
    case blockquote(AttributedString)
    case bulletList([AttributedString])
    case numberedList([AttributedString])
    case image(url: URL, caption: String?)
    case codeBlock(String)  // Keep as String for monospace rendering
    case horizontalRule
    case table(headers: [String], rows: [[String]])
    case embed(html: String, estimatedHeight: CGFloat)
    case video(url: URL, posterURL: URL?)

    var id: String {
        switch self {
        case .paragraph(let text):
            return "p-\(String(text.characters.prefix(20)).hashValue)"
        case .heading(let level, let text):
            return "h\(level)-\(String(text.characters).hashValue)"
        case .blockquote(let text):
            return "bq-\(String(text.characters.prefix(20)).hashValue)"
        case .bulletList(let items):
            return "ul-\(items.count)-\(items.first.map { String($0.characters.prefix(10)).hashValue } ?? 0)"
        case .numberedList(let items):
            return "ol-\(items.count)-\(items.first.map { String($0.characters.prefix(10)).hashValue } ?? 0)"
        case .image(let url, _):
            return "img-\(url.absoluteString.hashValue)"
        case .codeBlock(let code):
            return "code-\(code.prefix(20).hashValue)"
        case .horizontalRule:
            // Stable across body re-evals, but intentionally not unique:
            // every HR shares `"hr"`. Do not `ForEach` bare `ContentBlock`s.
            // `ArticleContentView` wraps rows as `IndexedContentBlock` with
            // id `"\(index)-\(block.id)"` so multiple HRs stay distinct.
            return "hr"
        case .table(let headers, _):
            return "table-\(headers.joined().hashValue)"
        case .embed(let html, _):
            return "embed-\(html.prefix(30).hashValue)"
        case .video(let url, _):
            return "video-\(url.absoluteString.hashValue)"
        }
    }

    /// Whether this block requires WKWebView for rendering instead of native SwiftUI
    var requiresWebView: Bool {
        switch self {
        case .embed:
            return true
        case .video:
            return true
        case .table(_, let rows):
            let maxColumns = rows.map(\.count).max() ?? 0
            return maxColumns > 4 || rows.count > 10
        default:
            return false
        }
    }
}
