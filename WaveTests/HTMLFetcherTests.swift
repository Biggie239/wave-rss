import Testing
import Foundation
@testable import Wave

@MainActor
struct HTMLFetcherTests {

    // MARK: - prepareFetchURL

    @Test func prepareFetchURLKeepsHTTPS() throws {
        let url = try #require(URL(string: "https://example.com/article"))
        let prepared = try HTMLFetcher.prepareFetchURL(url)
        #expect(prepared == url)
    }

    @Test func prepareFetchURLUpgradesHTTPToHTTPS() throws {
        let url = try #require(URL(string: "http://example.com/article"))
        let prepared = try HTMLFetcher.prepareFetchURL(url)
        #expect(prepared.scheme == "https")
        #expect(prepared.host == "example.com")
        #expect(prepared.path == "/article")
    }

    @Test(arguments: [
        ("javascript:alert(1)", "javascript"),
        ("file:///etc/passwd", "file"),
        ("data:text/html,hi", "data"),
        ("ftp://example.com/article", "ftp"),
        ("about:blank", "about")
    ])
    func prepareFetchURLRejectsUnsupportedScheme(raw: String, scheme: String) throws {
        let url = try #require(URL(string: raw))
        #expect(throws: HTMLFetchError.unsupportedScheme(scheme)) {
            try HTMLFetcher.prepareFetchURL(url)
        }
    }

    @Test func prepareFetchURLRejectsHTTPSWithoutHost() throws {
        let url = try #require(URL(string: "https:///path-only"))
        #expect(throws: HTMLFetchError.missingHost) {
            try HTMLFetcher.prepareFetchURL(url)
        }
    }

    @Test func prepareFetchURLRejectsMixedCaseJavascriptScheme() throws {
        let url = try #require(URL(string: "JavaScript:alert(1)"))
        #expect(throws: HTMLFetchError.unsupportedScheme("javascript")) {
            try HTMLFetcher.prepareFetchURL(url)
        }
    }

    @Test func fetchRejectsJavascriptURLBeforeNetworking() async throws {
        let url = try #require(URL(string: "javascript:alert(1)"))
        await #expect(throws: HTMLFetchError.unsupportedScheme("javascript")) {
            try await HTMLFetcher().fetch(url)
        }
    }

    // MARK: - stripTrackingParams

    @Test func stripsAllUTMParams() {
        let url = URL(string: "https://example.com/article?utm_source=newsletter&utm_medium=email&utm_campaign=spring&utm_content=cta&utm_term=ai")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        #expect(cleaned.absoluteString == "https://example.com/article")
    }

    @Test func stripsClickIdentifiers() {
        let url = URL(string: "https://example.com/post?fbclid=abc123&gclid=xyz789&msclkid=qqq")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        #expect(cleaned.absoluteString == "https://example.com/post")
    }

    @Test func stripsMailchimpIdentifiers() {
        let url = URL(string: "https://example.com/post?mc_cid=abcd&mc_eid=efgh")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        #expect(cleaned.absoluteString == "https://example.com/post")
    }

    @Test func preservesNonTrackingParams() {
        let url = URL(string: "https://example.com/post?id=42&page=2&utm_source=x")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        // Order of remaining params is preserved.
        #expect(cleaned.absoluteString == "https://example.com/post?id=42&page=2")
    }

    @Test func returnsURLUnchangedWhenNoQueryParams() {
        let url = URL(string: "https://example.com/post")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        #expect(cleaned == url)
    }

    @Test func returnsURLUnchangedWhenNoTrackingParams() {
        let url = URL(string: "https://example.com/post?id=42")!
        let cleaned = HTMLFetcher.stripTrackingParams(from: url)
        #expect(cleaned == url)
    }

    // MARK: - parseCharset (Content-Type)

    @Test func parseCharsetFromStandardContentType() {
        #expect(HTMLFetcher.parseCharset(in: "text/html; charset=utf-8") == "utf-8")
    }

    @Test func parseCharsetFromQuotedValue() {
        #expect(HTMLFetcher.parseCharset(in: "text/html; charset=\"ISO-8859-1\"") == "ISO-8859-1")
    }

    @Test func parseCharsetCaseInsensitive() {
        #expect(HTMLFetcher.parseCharset(in: "TEXT/HTML; CHARSET=Windows-1252") == "Windows-1252")
    }

    @Test func parseCharsetReturnsNilWhenAbsent() {
        #expect(HTMLFetcher.parseCharset(in: "text/html") == nil)
    }

    // MARK: - parseMetaCharset

    @Test func parseMetaCharsetShortForm() {
        let html = "<html><head><meta charset=\"utf-8\"></head><body>x</body></html>"
        #expect(HTMLFetcher.parseMetaCharset(in: html) == "utf-8")
    }

    @Test func parseMetaCharsetUnquoted() {
        let html = "<html><head><meta charset=utf-8></head><body>x</body></html>"
        #expect(HTMLFetcher.parseMetaCharset(in: html) == "utf-8")
    }

    @Test func parseMetaCharsetHttpEquiv() {
        let html = "<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=ISO-8859-1\"></head></html>"
        #expect(HTMLFetcher.parseMetaCharset(in: html) == "ISO-8859-1")
    }

    @Test func parseMetaCharsetReturnsNilWhenAbsent() {
        let html = "<html><head><title>No charset</title></head></html>"
        #expect(HTMLFetcher.parseMetaCharset(in: html) == nil)
    }

    // MARK: - ianaCharsetToEncoding

    @Test func mapsCommonEncodings() {
        #expect(HTMLFetcher.ianaCharsetToEncoding("utf-8") == .utf8)
        #expect(HTMLFetcher.ianaCharsetToEncoding("UTF-8") == .utf8)
        #expect(HTMLFetcher.ianaCharsetToEncoding("iso-8859-1") == .isoLatin1)
        #expect(HTMLFetcher.ianaCharsetToEncoding("latin1") == .isoLatin1)
        #expect(HTMLFetcher.ianaCharsetToEncoding("windows-1252") == .windowsCP1252)
        #expect(HTMLFetcher.ianaCharsetToEncoding("Shift_JIS") == .shiftJIS)
    }

    @Test func returnsNilForUnknownCharset() {
        #expect(HTMLFetcher.ianaCharsetToEncoding("klingon") == nil)
    }

    // MARK: - inferEncoding

    @Test func infersEncodingFromContentTypeHeader() {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=ISO-8859-1"]
        )!
        let encoding = HTMLFetcher.inferEncoding(from: response, data: Data())
        #expect(encoding == .isoLatin1)
    }

    @Test func infersEncodingFromMetaWhenHeaderMissing() {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html"]
        )!
        let html = "<html><head><meta charset=\"windows-1252\"></head><body>x</body></html>"
        let encoding = HTMLFetcher.inferEncoding(from: response, data: Data(html.utf8))
        #expect(encoding == .windowsCP1252)
    }

    @Test func defaultsToUTF8WhenNoCharsetSignal() {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: [:]
        )!
        let encoding = HTMLFetcher.inferEncoding(from: response, data: Data())
        #expect(encoding == .utf8)
    }

    // MARK: - decodeHTML

    @Test func decodesUTF8Body() {
        let body = "Some content with Ümläüts and 漢字"
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=utf-8"]
        )!
        let decoded = HTMLFetcher.decodeHTML(Data(body.utf8), response: response)
        #expect(decoded == body)
    }

    @Test func decodesLatin1Body() {
        let body = "Café résumé"
        let data = body.data(using: .isoLatin1)!
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=iso-8859-1"]
        )!
        let decoded = HTMLFetcher.decodeHTML(data, response: response)
        #expect(decoded == body)
    }

    @Test func fallsBackToUTF8WhenInferredEncodingFails() {
        // Misdeclared charset: server says latin-1 but body is actually UTF-8.
        let body = "漢字 only encodable in UTF-8"
        let data = Data(body.utf8)
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=utf-8"]
        )!
        let decoded = HTMLFetcher.decodeHTML(data, response: response)
        #expect(decoded == body)
    }
}
