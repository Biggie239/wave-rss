import Foundation

enum ArticleDirection {
    case above
    case below
}

func unreadDirectionalTargets(
    in orderedArticles: [Article],
    around currentID: UUID,
    direction: ArticleDirection
) -> [Article] {
    guard let currentIndex = orderedArticles.firstIndex(where: { $0.id == currentID }) else {
        return []
    }

    let directionalSlice: ArraySlice<Article>
    switch direction {
    case .above:
        directionalSlice = orderedArticles[..<currentIndex]
    case .below:
        let startIndex = orderedArticles.index(after: currentIndex)
        directionalSlice = orderedArticles[startIndex..<orderedArticles.endIndex]
    }

    return directionalSlice.filter { !$0.isRead }
}
