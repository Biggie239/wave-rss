import Foundation
import Testing
@testable import Wave

struct FeedsFolderRouteTests {
    @Test func folderAndAllArticlesRoutesStayDistinctForSameID() {
        let id = UUID()
        #expect(FeedsFolderRoute.folder(id) != FeedsFolderRoute.allArticles(id))
    }

    @Test func sameCaseAndIDAreEqual() {
        let id = UUID()
        #expect(FeedsFolderRoute.folder(id) == FeedsFolderRoute.folder(id))
        #expect(FeedsFolderRoute.allArticles(id) == FeedsFolderRoute.allArticles(id))
    }

    @Test func differentIDsAreNotEqual() {
        #expect(FeedsFolderRoute.folder(UUID()) != FeedsFolderRoute.folder(UUID()))
        #expect(FeedsFolderRoute.allArticles(UUID()) != FeedsFolderRoute.allArticles(UUID()))
    }
}
