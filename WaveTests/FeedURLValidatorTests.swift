import Testing
import Foundation
@testable import Wave

/// Locks the contract of the unified feed-URL validator. Closes the
/// audit Security finding that the manual `AddFeedView` path was
/// just `URL(string:)`-checking while `FeedImportRouter` was
/// stricter — both paths now go through this validator.
struct FeedURLValidatorTests {

    // MARK: - Happy path

    @Test func keepsHttpsHostAndPath() throws {
        let url = try FeedURLValidator.normalize("https://example.com/feed.xml")
        #expect(url.absoluteString == "https://example.com/feed.xml")
    }

    @Test func upgradesHttpToHttps() throws {
        let url = try FeedURLValidator.normalize("http://example.com/feed.xml")
        #expect(url.scheme == "https")
        #expect(url.host == "example.com")
    }

    @Test func upgradesFeedSchemeToHttps() throws {
        let url = try FeedURLValidator.normalize("feed://example.com/rss")
        #expect(url.scheme == "https")
        #expect(url.absoluteString == "https://example.com/rss")
    }

    @Test func trimsWhitespace() throws {
        let url = try FeedURLValidator.normalize("   https://example.com/feed   ")
        #expect(url.absoluteString == "https://example.com/feed")
    }

    @Test func preservesQueryAndFragment() throws {
        let url = try FeedURLValidator.normalize("https://example.com/rss?cat=tech#latest")
        #expect(url.absoluteString == "https://example.com/rss?cat=tech#latest")
    }

    // MARK: - Rejected schemes

    @Test func rejectsJavascriptScheme() {
        #expect(throws: FeedURLValidator.ValidationError.unsupportedScheme("javascript")) {
            try FeedURLValidator.normalize("javascript:alert(1)")
        }
    }

    @Test func rejectsFileScheme() {
        // `FeedImportRouter` accepts `file://` for local OPML / .rss
        // imports, but the manual AddFeedView text-field is for remote
        // subscription URLs only — file:// from the keyboard is
        // always wrong.
        #expect(throws: FeedURLValidator.ValidationError.unsupportedScheme("file")) {
            try FeedURLValidator.normalize("file:///etc/passwd")
        }
    }

    @Test func rejectsDataScheme() {
        #expect(throws: FeedURLValidator.ValidationError.unsupportedScheme("data")) {
            try FeedURLValidator.normalize("data:text/html,<script>alert(1)</script>")
        }
    }

    // MARK: - Missing pieces

    @Test func rejectsEmptyInput() {
        #expect(throws: FeedURLValidator.ValidationError.empty) {
            try FeedURLValidator.normalize("")
        }
    }

    @Test func rejectsWhitespaceOnly() {
        #expect(throws: FeedURLValidator.ValidationError.empty) {
            try FeedURLValidator.normalize("   \n\t  ")
        }
    }

    @Test func rejectsMissingHost() {
        #expect(throws: FeedURLValidator.ValidationError.missingHost) {
            try FeedURLValidator.normalize("https:///path-only")
        }
    }

    @Test func rejectsSchemeOnly() {
        let error = #expect(throws: (any Error).self) {
            try FeedURLValidator.normalize("https://")
        }
        // URLComponents may report empty host or the URL may be
        // considered malformed depending on parser version. Both
        // are acceptable rejection paths.
        switch error as? FeedURLValidator.ValidationError {
        case .missingHost, .malformed:
            break
        default:
            Issue.record("Expected .missingHost or .malformed, got \(String(describing: error))")
        }
    }

    @Test func rejectsBareWordWithoutScheme() {
        // `URL(string: "example.com")` succeeds but the scheme is nil
        // → must be rejected so users don't get a silent failure.
        let error = #expect(throws: (any Error).self) {
            try FeedURLValidator.normalize("example.com")
        }
        // Nil scheme falls into the `.malformed` branch in the
        // switch since the lowercased scheme string is empty.
        switch error as? FeedURLValidator.ValidationError {
        case .malformed, .unsupportedScheme:
            break
        default:
            Issue.record("Expected rejection, got \(String(describing: error))")
        }
    }
}
