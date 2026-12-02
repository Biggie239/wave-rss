import Foundation

/// Decides how newly available Reader `fullContent` should be prepared
/// for display. Shared by open + extraction so both paths defer heavy
/// structured parsing for large bodies.
nonisolated enum ReaderFullContentPreparation {
    case useStoredBlocks
    case deferredStructuredParse
    case syncStructuredParse

    static func strategy(hasStoredBlocks: Bool, fullContent: String) -> ReaderFullContentPreparation {
        if hasStoredBlocks {
            return .useStoredBlocks
        }
        if ReaderPlainTextChunker.shouldLazyRender(fullContent) {
            return .deferredStructuredParse
        }
        return .syncStructuredParse
    }
}
