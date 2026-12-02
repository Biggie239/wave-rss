import Testing
import Foundation
@testable import Wave

/// Regression tests for `HTMLSanitizer`. Audit Critical #4 requires
/// that publisher HTML rendered in `WebContentBlockView` cannot bring
/// in `<script>`, `<style>`, untrusted `<iframe>` hosts, inline event
/// handlers, or unsafe URL schemes.
struct HTMLSanitizerTests {

    // MARK: - Drop-entirely tags

    @Test func stripsScriptTagAndContents() {
        let dirty = "<p>Hi</p><script>alert('xss')</script><p>Bye</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("<script") == false)
        #expect(clean.contains("alert") == false)
        #expect(clean.contains("Hi"))
        #expect(clean.contains("Bye"))
    }

    @Test func stripsStyleTagAndContents() {
        let dirty = "<style>body { background: url('http://tracker.example/pixel.gif'); }</style><p>x</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("<style") == false)
        #expect(clean.contains("tracker.example") == false)
    }

    @Test func stripsMetaRefresh() {
        let dirty = "<meta http-equiv=\"refresh\" content=\"0;url=http://evil.example\"><p>x</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("<meta") == false)
        #expect(clean.contains("evil.example") == false)
    }

    @Test func stripsForm() {
        let dirty = "<form action=\"http://evil.example\"><input name=\"x\"></form>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("<form") == false)
        #expect(clean.contains("<input") == false)
    }

    // MARK: - Attribute filtering

    @Test func stripsInlineEventHandlers() {
        let dirty = "<p onclick=\"alert(1)\" onmouseover=\"alert(2)\">Hi</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("onclick") == false)
        #expect(clean.contains("onmouseover") == false)
        #expect(clean.contains("Hi"))
    }

    @Test func stripsInlineStyleAttribute() {
        let dirty = "<p style=\"background:url('http://tracker/px.gif')\">Hi</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("style=") == false)
        #expect(clean.contains("tracker") == false)
    }

    @Test func stripsUnknownAttributesButKeepsTitleId() {
        let dirty = "<p id=\"foo\" data-tracker=\"yes\" title=\"hi\">x</p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("id="))
        #expect(clean.contains("title="))
        #expect(clean.contains("data-tracker") == false)
    }

    // MARK: - URL scheme allowlist

    @Test func stripsJavascriptHref() {
        let dirty = "<a href=\"javascript:alert(1)\">click</a>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("javascript:") == false)
    }

    @Test func keepsHttpsHref() {
        let dirty = "<a href=\"https://example.com/page\">click</a>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("https://example.com/page"))
    }

    @Test func keepsMailtoHref() {
        let dirty = "<a href=\"mailto:foo@example.com\">mail</a>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("mailto:foo@example.com"))
    }

    @Test func stripsJavascriptImgSrc() {
        let dirty = "<img src=\"javascript:alert(1)\" alt=\"x\">"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("javascript:") == false)
    }

    @Test func keepsDataImageSrc() {
        let dirty = "<img src=\"data:image/png;base64,iVBORw0KGgo=\" alt=\"x\">"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("data:image/png"))
    }

    @Test func stripsDataNonImageSrc() {
        let dirty = "<img src=\"data:text/html,<script>alert(1)</script>\" alt=\"x\">"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("data:text/html") == false)
    }

    // MARK: - Iframe host allowlist

    @Test func keepsYouTubeIframe() {
        let dirty = "<iframe src=\"https://www.youtube.com/embed/abc123\" allowfullscreen></iframe>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("youtube.com/embed/abc123"))
        // Sandbox should be enforced.
        #expect(clean.contains("sandbox"))
    }

    @Test func replacesUntrustedIframeWithPlaceholder() {
        let dirty = "<iframe src=\"https://evil.example/tracker\"></iframe>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("evil.example") == false)
        #expect(clean.contains("wave-blocked-embed"))
    }

    @Test func keepsVimeoIframe() {
        let dirty = "<iframe src=\"https://player.vimeo.com/video/123\"></iframe>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("player.vimeo.com"))
    }

    // MARK: - Tag allowlist behavior

    @Test func keepsTableStructure() {
        let dirty = "<table><thead><tr><th>A</th></tr></thead><tbody><tr><td>1</td></tr></tbody></table>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("<table"))
        #expect(clean.contains("<thead"))
        #expect(clean.contains("<tbody"))
        #expect(clean.contains("<th"))
        #expect(clean.contains("<td"))
    }

    @Test func unwrapsUnknownCustomElement() {
        // <my-widget> is unknown — children should survive.
        let dirty = "<my-widget><p>kept</p></my-widget>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("my-widget") == false)
        #expect(clean.contains("kept"))
    }

    @Test func stripsHTMLComments() {
        let dirty = "<p>A<!-- secret --></p>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("secret") == false)
        #expect(clean.contains("<!--") == false)
    }

    // MARK: - Tabnabbing defense

    @Test func forcesNoopenerOnTargetBlank() {
        let dirty = "<a href=\"https://example.com\" target=\"_blank\">x</a>"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("noopener"))
        #expect(clean.contains("noreferrer"))
    }

    // MARK: - Img lazy-loading default

    @Test func forcesLazyLoadingOnImg() {
        let dirty = "<img src=\"https://example.com/x.jpg\" alt=\"x\">"
        let clean = HTMLSanitizer.sanitize(dirty)
        #expect(clean.contains("loading=\"lazy\""))
    }

    // MARK: - Empty & malformed input

    @Test func emptyInputReturnsEmpty() {
        #expect(HTMLSanitizer.sanitize("") == "")
    }

    @Test func plainTextSurvivesWithoutMarkup() {
        let clean = HTMLSanitizer.sanitize("Just some plain text.")
        #expect(clean.contains("Just some plain text"))
    }
}
