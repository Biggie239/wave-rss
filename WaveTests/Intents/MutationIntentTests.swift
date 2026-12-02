import Testing
import Foundation
@testable import Wave

/// Arbitrary non-domain error used to trigger the `actionFailed` /
/// `feedCouldNotBeAdded` code-paths in the intent layer.
private struct SentinelStoreError: Error { }

@Suite(.tags(.intents))
@MainActor
struct MutationIntentTests {


    // MARK: - Helpers

    private func makeSeededStore() -> InMemoryArticleStore {
        let article = InMemoryArticleStore.SeededArticle(id: knownID, title: "Test Article", isRead: false, isReadLater: false)
        return InMemoryArticleStore(articles: [article])
    }

    private let knownID = UUID()

    // MARK: - MarkAsReadIntent: marks article read

    @Test func markAsReadCallsSetReadWithTrueAndCorrectID() async throws {
        let store = makeSeededStore()

        _ = try await MarkAsReadIntent.run(articleID: knownID, title: "Test Article", store: store)

        let snapshot = try await store.article(id: knownID)
        #expect(snapshot?.isRead == true)
    }

    @Test func markAsReadDialogContainsTitle() async throws {
        let store = makeSeededStore()

        let text = try await MarkAsReadIntent.run(articleID: knownID, title: "My Great Article", store: store)

        let quotedTitle = "My Great Article".localizedQuoted()
        #expect(text.contains(quotedTitle))
        #expect(text.count > quotedTitle.count)
        #expect(text.contains("%") == false)
    }

    @Test func markAsReadThrowsLocalizedErrorForUnknownID() async {
        let store = InMemoryArticleStore()  // empty — no articles
        let unknownID = UUID()

        do {
            _ = try await MarkAsReadIntent.run(articleID: unknownID, title: "Ghost", store: store)
            Issue.record("Expected IntentsError.articleNotFound")
        } catch IntentsError.articleNotFound {
            // pass — correct localized error
        } catch {
            Issue.record("Expected IntentsError.articleNotFound, got: \(error)")
        }
    }

    @Test func markAsReadErrorIsLocalized() {
        let error = IntentsError.articleNotFound
        let resource = error.localizedStringResource
        let description = String(localized: resource)

        #expect(description.isEmpty == false)
        #expect(description.lowercased().contains("error") == false)
    }

    // MARK: - SaveArticleIntent: saves article for later

    @Test func saveArticleCallsSetReadLaterWithTrueAndCorrectID() async throws {
        let store = makeSeededStore()

        _ = try await SaveArticleIntent.run(articleID: knownID, title: "Test Article", store: store)

        let snapshot = try await store.article(id: knownID)
        #expect(snapshot?.isReadLater == true)
    }

    @Test func saveArticleDialogContainsTitleAndConfirmationCopy() async throws {
        let store = makeSeededStore()

        let text = try await SaveArticleIntent.run(articleID: knownID, title: "Interesting Read", store: store)

        let quotedTitle = "Interesting Read".localizedQuoted()
        #expect(text.contains(quotedTitle))
        #expect(text.count > quotedTitle.count)
        #expect(text.contains("%") == false)
    }

    @Test func saveArticleThrowsLocalizedErrorForUnknownID() async {
        let store = InMemoryArticleStore()
        let unknownID = UUID()

        do {
            _ = try await SaveArticleIntent.run(articleID: unknownID, title: "Ghost", store: store)
            Issue.record("Expected IntentsError.articleNotFound")
        } catch IntentsError.articleNotFound {
            // pass
        } catch {
            Issue.record("Expected IntentsError.articleNotFound, got: \(error)")
        }
    }

    // MARK: - AddFeedIntent: adds a new feed

    @Test func addFeedReturnsDialogContainingFeedTitle() async throws {
        let store = InMemoryArticleStore()
        let url = try #require(URL(string: "https://example.com/feed.xml"))

        let text = try await AddFeedIntent.run(url: url, store: store)

        // InMemoryArticleStore uses url.host() as the title for new feeds.
        let quotedTitle = "example.com".localizedQuoted()
        #expect(text.contains(quotedTitle))
        #expect(text.count > quotedTitle.count)
        #expect(text.contains("%") == false)
    }

    @Test func addFeedSnapshotIsReturnedAndDialogContainsTitle() async throws {
        let store = InMemoryArticleStore()
        let url = try #require(URL(string: "https://tech.news/rss"))

        let text = try await AddFeedIntent.run(url: url, store: store)

        #expect(text.contains("tech.news"))
        // Verify the feed was actually inserted.
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 1)
    }

    @Test func addFeedWithHTTPURLIsAccepted() async throws {
        let store = InMemoryArticleStore()
        let httpURL = try #require(URL(string: "http://example.org/feed"))
        let httpsURL = try #require(URL(string: "https://example.org/feed"))

        _ = try await AddFeedIntent.run(url: httpURL, store: store)
        // The second call (https variant) must deduplicate — store covers normalisation.
        _ = try await AddFeedIntent.run(url: httpsURL, store: store)

        let feeds = try await store.allFeeds()
        // NOTE: InMemoryArticleStore does NOT perform http→https normalisation;
        // that transformation is done by SwiftDataArticleStore. The two URLs are
        // therefore distinct keys in the in-memory store and this results in 2 feeds.
        // SwiftDataArticleStore.addFeed HTTPS-normalisation is covered by
        // ArticleStoreTests.testSwiftDataAddFeedUpgradesHTTPAndDeduplicatesAgainstHTTPS.
        // Here we only assert that both calls succeed without throwing.
        #expect(feeds.count >= 1)
    }

    @Test func addFeedErrorIsLocalized() {
        let error = IntentsError.feedCouldNotBeAdded
        let resource = error.localizedStringResource
        let description = String(localized: resource)

        #expect(description.isEmpty == false)
        #expect(description.lowercased().contains("error") == false)
    }

    @Test func addFeedRejectsFileSchemeURL() async {
        let store = InMemoryArticleStore()
        let fileURL = try! #require(URL(string: "file:///etc/passwd"))

        do {
            _ = try await AddFeedIntent.run(url: fileURL, store: store)
            Issue.record("Expected IntentsError.invalidFeedURL for file:// URL")
        } catch IntentsError.invalidFeedURL {
            // pass — file:// must be rejected before reaching the store
        } catch {
            Issue.record("Expected IntentsError.invalidFeedURL, got: \(error)")
        }

        // Confirm nothing was persisted to the store.
        let feeds = try! await store.allFeeds()
        #expect(feeds.count == 0)
    }

    @Test func addFeedRejectsURLWithoutHost() async {
        let store = InMemoryArticleStore()
        // "https://" parses as a URL but has no host.
        let noHostURL = try! #require(URL(string: "https://"))

        do {
            _ = try await AddFeedIntent.run(url: noHostURL, store: store)
            Issue.record("Expected IntentsError.invalidFeedURL for URL without host")
        } catch IntentsError.invalidFeedURL {
            // pass
        } catch {
            Issue.record("Expected IntentsError.invalidFeedURL, got: \(error)")
        }
    }

    @Test func addFeedInvalidFeedURLIsLocalized() {
        let error = IntentsError.invalidFeedURL
        let resource = error.localizedStringResource
        let description = String(localized: resource)

        #expect(description.isEmpty == false)
        #expect(description.lowercased().contains("error") == false)
        // "http" is the actionable hint and must survive every translation.
        #expect(description.lowercased().contains("http"))
    }

    // MARK: - Error mapping: actionFailed

    @Test func markAsReadSurfacesActionFailedOnGenericStoreError() async throws {
        let store = makeSeededStore()
        await store.setErrorToThrow(SentinelStoreError())

        do {
            _ = try await MarkAsReadIntent.run(articleID: knownID, title: "Test Article", store: store)
            Issue.record("Expected IntentsError.actionFailed")
        } catch IntentsError.actionFailed {
            // pass — generic store errors must not surface as articleNotFound
        } catch {
            Issue.record("Expected IntentsError.actionFailed, got: \(error)")
        }
    }

    @Test func saveArticleSurfacesActionFailedOnGenericStoreError() async throws {
        let store = makeSeededStore()
        await store.setErrorToThrow(SentinelStoreError())

        do {
            _ = try await SaveArticleIntent.run(articleID: knownID, title: "Test Article", store: store)
            Issue.record("Expected IntentsError.actionFailed")
        } catch IntentsError.actionFailed {
            // pass
        } catch {
            Issue.record("Expected IntentsError.actionFailed, got: \(error)")
        }
    }

    @Test func addFeedSurfacesFeedCouldNotBeAddedOnStoreError() async throws {
        let store = InMemoryArticleStore()
        await store.setErrorToThrow(SentinelStoreError())
        let url = try #require(URL(string: "https://example.com/feed.xml"))

        do {
            _ = try await AddFeedIntent.run(url: url, store: store)
            Issue.record("Expected IntentsError.feedCouldNotBeAdded")
        } catch IntentsError.feedCouldNotBeAdded {
            // pass
        } catch {
            Issue.record("Expected IntentsError.feedCouldNotBeAdded, got: \(error)")
        }
    }

    @Test func actionFailedErrorIsLocalized() {
        let error = IntentsError.actionFailed
        let resource = error.localizedStringResource
        let description = String(localized: resource)

        #expect(description.isEmpty == false)
        #expect(description.lowercased().contains("error") == false)
        #expect(description != String(localized: IntentsError.articleNotFound.localizedStringResource))
    }
}
