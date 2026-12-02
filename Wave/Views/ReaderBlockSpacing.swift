import SwiftUI

struct ReaderBlockSpacing {
    static func spacingAfter(
        block: ContentBlock,
        nextBlock: ContentBlock,
        density: ReaderDensity,
        fontSize: CGFloat
    ) -> CGFloat {
        let base = density.blockSpacing

        switch (block.readerDisplayType, nextBlock.readerDisplayType) {
        case (.heading, .heading):
            return base * 0.6
        case (.heading, .paragraph),
             (.heading, .bulletList),
             (.heading, .numberedList),
             (.heading, .blockquote):
            return base * 0.4
        case (.paragraph, .paragraph):
            return max(base, fontSize * 0.9)
        case (.paragraph, .heading),
             (.bulletList, .heading),
             (.numberedList, .heading),
             (.blockquote, .heading),
             (.image, .heading),
             (.table, .heading):
            return base * 1.8
        case (.image, _),
             (_, .image):
            return base * 1.4
        default:
            return base
        }
    }
}

private enum ReaderBlockDisplayType {
    case heading
    case paragraph
    case blockquote
    case bulletList
    case numberedList
    case image
    case codeBlock
    case table
    case embed
    case video
    case horizontalRule
}

private extension ContentBlock {
    var readerDisplayType: ReaderBlockDisplayType {
        switch self {
        case .heading:
            return .heading
        case .paragraph:
            return .paragraph
        case .blockquote:
            return .blockquote
        case .bulletList:
            return .bulletList
        case .numberedList:
            return .numberedList
        case .image:
            return .image
        case .codeBlock:
            return .codeBlock
        case .table:
            return .table
        case .embed:
            return .embed
        case .video:
            return .video
        case .horizontalRule:
            return .horizontalRule
        }
    }
}
