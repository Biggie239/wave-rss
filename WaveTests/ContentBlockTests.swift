import Testing
import Foundation
@testable import Wave

struct ContentBlockTests {

    @Test func tableBlockEncodesAndDecodes() throws {
        let table = ContentBlock.table(
            headers: ["Name", "Age"],
            rows: [["Alice", "30"], ["Bob", "25"]]
        )
        let data = try JSONEncoder().encode([table])
        let decoded = try JSONDecoder().decode([ContentBlock].self, from: data)
        #expect(decoded.count == 1)
        if case .table(let headers, let rows) = decoded[0] {
            #expect(headers == ["Name", "Age"])
            #expect(rows.count == 2)
        } else {
            Issue.record("Expected table block")
        }
    }

    @Test func embedBlockEncodesAndDecodes() throws {
        let embed = ContentBlock.embed(html: "<iframe src='https://example.com'></iframe>", estimatedHeight: 300)
        let data = try JSONEncoder().encode([embed])
        let decoded = try JSONDecoder().decode([ContentBlock].self, from: data)
        #expect(decoded.count == 1)
        if case .embed(let html, let height) = decoded[0] {
            #expect(html.contains("iframe"))
            #expect(height == 300)
        } else {
            Issue.record("Expected embed block")
        }
    }

    @Test func videoBlockEncodesAndDecodes() throws {
        let video = ContentBlock.video(url: URL(string: "https://youtube.com/watch?v=123")!, posterURL: nil)
        let data = try JSONEncoder().encode([video])
        let decoded = try JSONDecoder().decode([ContentBlock].self, from: data)
        #expect(decoded.count == 1)
        if case .video(let url, let poster) = decoded[0] {
            #expect(url.absoluteString == "https://youtube.com/watch?v=123")
            #expect(poster == nil)
        } else {
            Issue.record("Expected video block")
        }
    }

    @Test func existingBlocksStillDecode() throws {
        let blocks: [ContentBlock] = [
            .paragraph(AttributedString("Hello world")),
            .heading(level: 2, text: AttributedString("Title")),
            .codeBlock("let x = 1"),
            .horizontalRule
        ]
        let data = try JSONEncoder().encode(blocks)
        let decoded = try JSONDecoder().decode([ContentBlock].self, from: data)
        #expect(decoded.count == 4)
    }

    @Test func requiresWebView() {
        #expect(ContentBlock.embed(html: "<iframe/>", estimatedHeight: 200).requiresWebView)
        #expect(ContentBlock.video(url: URL(string: "https://example.com")!, posterURL: nil).requiresWebView)
        // Small table (<=10 rows, <=4 cols) does NOT require WebView
        #expect(ContentBlock.table(headers: ["A"], rows: [["1"], ["2"]]).requiresWebView == false)
        // Larger table width requires WebView
        #expect(ContentBlock.table(headers: ["A", "B", "C", "D", "E"], rows: [["1", "2", "3", "4", "5"]]).requiresWebView)
        // Larger table height requires WebView
        #expect(ContentBlock.table(headers: ["A"], rows: [["1"], ["2"], ["3"], ["4"]]).requiresWebView == false)
        // Height threshold: More than 10 rows requires WebView
        let longRows = Array(repeating: ["1"], count: 11)
        #expect(ContentBlock.table(headers: ["A"], rows: longRows).requiresWebView)
        // Regular blocks don't require WebView
        #expect(ContentBlock.paragraph(AttributedString("text")).requiresWebView == false)
        #expect(ContentBlock.codeBlock("code").requiresWebView == false)
    }

    @Test func videoBlockWithPosterEncodesAndDecodes() throws {
        let video = ContentBlock.video(
            url: URL(string: "https://youtube.com/watch?v=456")!,
            posterURL: URL(string: "https://img.youtube.com/vi/456/0.jpg")
        )
        let data = try JSONEncoder().encode([video])
        let decoded = try JSONDecoder().decode([ContentBlock].self, from: data)
        #expect(decoded.count == 1)
        if case .video(let url, let poster) = decoded[0] {
            #expect(url.absoluteString == "https://youtube.com/watch?v=456")
            #expect(poster != nil)
            #expect(poster?.absoluteString == "https://img.youtube.com/vi/456/0.jpg")
        } else {
            Issue.record("Expected video block")
        }
    }

    @Test func tableIdComputation() {
        let table = ContentBlock.table(headers: ["Name", "Age"], rows: [["Alice", "30"]])
        #expect(table.id.hasPrefix("table-"))
    }

    @Test func embedIdComputation() {
        let embed = ContentBlock.embed(html: "<iframe src='test'></iframe>", estimatedHeight: 200)
        #expect(embed.id.hasPrefix("embed-"))
    }

    @Test func videoIdComputation() {
        let video = ContentBlock.video(url: URL(string: "https://example.com/video.mp4")!, posterURL: nil)
        #expect(video.id.hasPrefix("video-"))
    }

    @Test func horizontalRuleIdIsStableAcrossInstances() {
        let a = ContentBlock.horizontalRule
        let b = ContentBlock.horizontalRule
        #expect(a.id == "hr")
        #expect(a.id == b.id)
    }

    @Test func indexedHorizontalRulesAtDifferentIndicesHaveDistinctIds() {
        // Bare ContentBlock.horizontalRule ids collide; ArticleContentView
        // uniqueness comes from IndexedContentBlock.
        let first = IndexedContentBlock(index: 0, block: .horizontalRule)
        let second = IndexedContentBlock(index: 3, block: .horizontalRule)
        #expect(first.id == "0-hr")
        #expect(second.id == "3-hr")
        #expect(first.id != second.id)
    }
}
