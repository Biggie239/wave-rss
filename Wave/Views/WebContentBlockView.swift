import SwiftUI
import WebKit

/// Renders HTML content in an inline WKWebView, themed to match the reading theme.
/// Used for complex blocks (embeds, iframes, large tables) that can't render natively.
struct WebContentBlockView: UIViewRepresentable {
    let html: String
    let estimatedHeight: CGFloat
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    let fontSize: CGFloat
    let lineHeight: CGFloat
    @Binding var contentHeight: CGFloat

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Inline article fallback is transient: do not persist cookies,
        // localStorage, or service workers between launches.
        config.websiteDataStore = .nonPersistent()
        // Tables / embed HTML fragments are user-supplied content from
        // RSS sources we do not control — disable page-level JavaScript
        // to neutralise XSS / drive-by execution. Native
        // `evaluateJavaScript(...)` for the height measurement keeps
        // working (Apple docs: native API runs irrespective of this
        // page-level toggle).
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = false
        config.defaultWebpagePreferences = pagePrefs

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(theme.backgroundColor)
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.navigationDelegate = context.coordinator

        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Sanitize publisher HTML before interpolation. Drops `<script>`,
        // `<style>`, `<form>`, inline `style`/`on*` handlers, untrusted
        // iframes, and unsafe URL schemes. JS is already disabled via
        // `WKWebpagePreferences.allowsContentJavaScript = false`, but
        // sanitization closes resource-leak vectors that JS-disable
        // alone doesn't (tracking pixels, CSS `url(...)`, meta-refresh).
        let safeHTML = HTMLSanitizer.sanitize(html)
        let styledHTML = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
            <style>
                \(theme.cssVariables)
                * { margin: 0; padding: 0; box-sizing: border-box; }
                body {
                    background-color: transparent;
                    color: var(--text-color);
                    font-family: \(fontFamily.cssFontFamily);
                    font-size: \(Int(fontSize))px;
                    line-height: \(String(format: "%.2f", lineHeight));
                    overflow: hidden;
                }
                .reader-content {
                    color: var(--text-color);
                }
                .wave-blocked-embed {
                    padding: 12px;
                    margin: 8px 0;
                    border: 1px dashed var(--divider-color);
                    border-radius: 8px;
                    color: var(--secondary-text-color);
                    font-size: 0.9em;
                    text-align: center;
                }
                a { color: var(--link-color); }
                table {
                    width: 100%;
                    border-collapse: collapse;
                    margin: 8px 0;
                }
                th, td {
                    padding: 8px;
                    border: 1px solid var(--divider-color);
                    text-align: left;
                    vertical-align: top;
                }
                th {
                    background: var(--code-bg);
                    font-weight: 600;
                }
                iframe {
                    width: 100%;
                    border: none;
                    border-radius: 8px;
                }
                img {
                    max-width: 100%;
                    height: auto;
                    border-radius: 8px;
                }
                pre, code {
                    background: var(--code-bg);
                    border-radius: 4px;
                    padding: 2px 4px;
                    font-family: 'SF Mono', Menlo, Consolas, monospace;
                    font-size: 0.9em;
                }
                pre {
                    padding: 12px;
                    overflow-x: auto;
                }
                blockquote {
                    border-left: 3px solid var(--blockquote-border);
                    padding-left: 12px;
                    margin: 8px 0;
                    color: var(--secondary-text-color);
                }
            </style>
        </head>
        <body>
            <main class="reader-content">\(safeHTML)</main>
        </body>
        </html>
        """

        webView.loadHTMLString(styledHTML, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: WebContentBlockView

        init(parent: WebContentBlockView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let script = "Math.max(0, Math.ceil(document.documentElement.scrollHeight || document.body.scrollHeight))"
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                guard let self = self else { return }
                guard let value = result as? NSNumber else { return }
                let height = max(CGFloat(value.doubleValue), 0)
                guard height > 0 else { return }

                Task { @MainActor in
                    self.parent.contentHeight = height
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            // Allow only the initial in-frame `loadHTMLString(html, baseURL: nil)`
            // — that loads with `about:blank`-style request. Any other
            // top-level navigation triggered by the article fragment
            // (meta-refresh, JS redirect, form submit) is rejected.
            if navigationAction.navigationType == .other,
               navigationAction.targetFrame?.isMainFrame == true {
                let urlString = navigationAction.request.url?.absoluteString
                if urlString == nil || urlString == "about:blank" {
                    return .allow
                }
                return .cancel
            }

            // External links: only user-initiated http/https, opened in
            // the system browser. Block tel:, mailto:, javascript:,
            // data:, file:, custom schemes, and anything non-user-driven.
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                await MainActor.run {
                    UIApplication.shared.open(url)
                }
                return .cancel
            }

            return .cancel
        }
    }
}
