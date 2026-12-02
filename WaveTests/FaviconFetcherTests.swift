import Testing
import Foundation
@testable import Wave

@MainActor
struct FaviconFetcherTests {
    @Test func parseFaviconFromHTMLWithSwiftSoup() {
        let html = """
        <html><head>
            <link rel="icon" href="/favicon.ico">
            <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon-180.png">
        </head><body></body></html>
        """
        let fetcher = FaviconFetcher()
        let result = fetcher.parseFaviconFromHTML(html, baseURL: URL(string: "https://example.com")!)
        #expect(result != nil)
        // Should prefer apple-touch-icon (higher quality)
        #expect(result!.absoluteString.contains("apple-touch-icon"))
    }

    @Test func parseFaviconFallsBackToOGImage() {
        let html = """
        <html><head>
            <meta property="og:image" content="https://example.com/og-brand.png">
        </head><body></body></html>
        """
        let fetcher = FaviconFetcher()
        let result = fetcher.parseFaviconFromHTML(html, baseURL: URL(string: "https://example.com")!)
        #expect(result != nil)
        #expect(result!.absoluteString.contains("og-brand"))
    }

    @Test func buildGoogleFaviconURLUsesSz128() {
        let fetcher = FaviconFetcher()
        let url = fetcher.buildGoogleFaviconURL(for: URL(string: "https://example.com")!)
        #expect(url != nil)
        #expect(url!.absoluteString.contains("sz=128"))
    }

    @Test func buildGoogleFaviconURLIncludesHost() {
        let fetcher = FaviconFetcher()
        let url = fetcher.buildGoogleFaviconURL(for: URL(string: "https://example.com/path")!)
        #expect(url != nil)
        #expect(url!.absoluteString.contains("domain=example.com"))
    }

    @Test func parseFaviconResolvesRelativeHrefs() {
        let html = """
        <html><head>
            <link rel="icon" href="/static/favicon-32x32.png">
        </head></html>
        """
        let fetcher = FaviconFetcher()
        let result = fetcher.parseFaviconFromHTML(html, baseURL: URL(string: "https://news.example.com/section/")!)
        #expect(result != nil)
        // Relative href starting with "/" should resolve to host root
        #expect(result?.absoluteString == "https://news.example.com/static/favicon-32x32.png")
    }

    @Test func parseFaviconPrefersLargestIcon() {
        let html = """
        <html><head>
            <link rel="apple-touch-icon" sizes="57x57" href="/icon-57.png">
            <link rel="apple-touch-icon" sizes="180x180" href="/icon-180.png">
            <link rel="apple-touch-icon" sizes="120x120" href="/icon-120.png">
        </head></html>
        """
        let fetcher = FaviconFetcher()
        let result = fetcher.parseFaviconFromHTML(html, baseURL: URL(string: "https://example.com")!)
        #expect(result != nil)
        #expect(result!.absoluteString.contains("icon-180"))
    }

    @Test func parseFaviconReturnsNilForEmptyHTML() {
        let fetcher = FaviconFetcher()
        let result = fetcher.parseFaviconFromHTML("<html><head></head><body></body></html>",
                                                   baseURL: URL(string: "https://example.com")!)
        #expect(result == nil)
    }
}
