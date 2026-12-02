import Foundation
import JavaScriptCore

struct MozillaReadabilityBenchmarkExtractor {
    enum ExtractionError: Error {
        case failedToLoadScripts
        case failedToCreateContext
        case javaScriptException(String)
        case invalidResult
    }

    private let jsBundle: String

    init() throws {
        let baseURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Vendor/MozillaReadability", isDirectory: true)

        let parserURL = baseURL.appendingPathComponent("JSDOMParser.js")
        let readabilityURL = baseURL.appendingPathComponent("Readability.js")

        guard
            let parserScript = try? String(contentsOf: parserURL, encoding: .utf8),
            let readabilityScript = try? String(contentsOf: readabilityURL, encoding: .utf8)
        else {
            throw ExtractionError.failedToLoadScripts
        }

        self.jsBundle = [
            Self.urlPolyfill,
            parserScript,
            readabilityScript
        ].joined(separator: "\n\n")
    }

    func extract(from html: String, baseURL: URL? = nil) throws -> ArticleExtractionBenchmarkResult {
        guard let context = JSContext() else {
            throw ExtractionError.failedToCreateContext
        }

        var exceptionMessage: String?
        context.exceptionHandler = { _, exception in
            exceptionMessage = exception?.toString()
        }

        context.setObject(html, forKeyedSubscript: "waveHTML" as NSString)
        context.setObject(baseURL?.absoluteString ?? "https://example.com/article", forKeyedSubscript: "waveBaseURL" as NSString)

        _ = context.evaluateScript(jsBundle)
        if let exceptionMessage {
            throw ExtractionError.javaScriptException(exceptionMessage)
        }

        let script = """
        (function() {
          var parser = new JSDOMParser();
          var doc = parser.parse(String(waveHTML), String(waveBaseURL));
          if (!doc || !doc.documentElement) {
            return JSON.stringify({
              textContent: "",
              contentHTML: "",
              errorDescription: "invalid-document"
            });
          }
          var article = new Readability(doc, {
            charThreshold: 140,
            keepClasses: false
          }).parse();

          if (!article) {
            return JSON.stringify({
              textContent: "",
              contentHTML: "",
              errorDescription: "no-article"
            });
          }

          return JSON.stringify({
            textContent: article.textContent || "",
            contentHTML: article.content || "",
            errorDescription: null
          });
        })();
        """

        guard let value = context.evaluateScript(script)?.toString(),
              let data = value.data(using: .utf8)
        else {
            throw ExtractionError.invalidResult
        }

        if let exceptionMessage {
            throw ExtractionError.javaScriptException(exceptionMessage)
        }

        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw ExtractionError.invalidResult
        }

        return ArticleExtractionBenchmarkResult(
            textContent: decoded.textContent.trimmingCharacters(in: .whitespacesAndNewlines),
            contentHTML: decoded.contentHTML,
            errorDescription: decoded.errorDescription
        )
    }

    private struct Payload: Decodable {
        let textContent: String
        let contentHTML: String
        let errorDescription: String?
    }

    private static let urlPolyfill = """
    var console = { log: function(){}, warn: function(){}, error: function(){} };
    var globalThis = this;
    var self = this;
    var window = this;
    function URL(url, base) {
      function hasScheme(value) {
        return /^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(value);
      }
      function originOf(value) {
        var match = String(value || "").match(/^([a-zA-Z][a-zA-Z0-9+.-]*:\\/\\/[^\\/]+)/);
        return match ? match[1] : "";
      }
      function directoryOf(value) {
        var stringValue = String(value || "");
        var lastSlash = stringValue.lastIndexOf("/");
        return lastSlash >= 0 ? stringValue.slice(0, lastSlash + 1) : stringValue;
      }
      var raw = String(url || "");
      var resolved = raw;
      if (!hasScheme(raw)) {
        if (raw.indexOf("//") === 0) {
          var baseSchemeMatch = String(base || "").match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)/);
          resolved = (baseSchemeMatch ? baseSchemeMatch[1] : "https:") + raw;
        } else if (raw.indexOf("/") === 0) {
          resolved = originOf(base) + raw;
        } else {
          resolved = directoryOf(base) + raw;
        }
      }
      this.href = resolved;
    }
    """
}
