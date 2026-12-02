import Testing
import Foundation
@testable import Wave

struct ContentBlockExtractionTests {
    let extractor = ArticleExtractor()

    @Test func extractsTableFromHTML() {
        let html = """
        <article>
            <p>Some text before the table.</p>
            <table><thead><tr><th>Name</th><th>Value</th></tr></thead>
            <tbody><tr><td>Alpha</td><td>100</td></tr><tr><td>Beta</td><td>200</td></tr></tbody></table>
            <p>Some text after.</p>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let tableBlocks = blocks.filter { if case .table = $0 { return true }; return false }
        #expect(tableBlocks.count == 1)
        if case .table(let headers, let rows) = tableBlocks.first {
            #expect(headers == ["Name", "Value"])
            #expect(rows.count == 2)
            #expect(rows[0] == ["Alpha", "100"])
        }
    }

    @Test func extractsTableWithoutThead() {
        let html = """
        <article>
            <table><tr><td>A</td><td>B</td></tr><tr><td>1</td><td>2</td></tr></table>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let tableBlocks = blocks.filter { if case .table = $0 { return true }; return false }
        #expect(tableBlocks.count == 1)
        if case .table(let headers, let rows) = tableBlocks.first {
            #expect(headers.isEmpty)
            #expect(rows.count == 2)
        }
    }

    @Test func extractsIframeAsEmbed() {
        let html = """
        <article>
            <p>Watch this video:</p>
            <iframe src="https://www.youtube.com/embed/abc123" width="560" height="315"></iframe>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let embedBlocks = blocks.filter { if case .embed = $0 { return true }; return false }
        #expect(embedBlocks.count == 1)
        if case .embed(let embedHtml, let height) = embedBlocks.first {
            #expect(embedHtml.contains("youtube.com"))
            #expect(height == 315)
        }
    }

    @Test func extractsIframeWithoutHeight() {
        let html = """
        <article>
            <iframe src="https://example.com/embed"></iframe>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let embedBlocks = blocks.filter { if case .embed = $0 { return true }; return false }
        #expect(embedBlocks.count == 1)
        if case .embed(_, let height) = embedBlocks.first {
            #expect(height == 300)
        }
    }

    @Test func extractsVideoTag() {
        let html = """
        <article>
            <video src="https://example.com/video.mp4" poster="https://example.com/poster.jpg"></video>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let videoBlocks = blocks.filter { if case .video = $0 { return true }; return false }
        #expect(videoBlocks.count == 1)
        if case .video(let url, let poster) = videoBlocks.first {
            #expect(url.absoluteString == "https://example.com/video.mp4")
            #expect(poster?.absoluteString == "https://example.com/poster.jpg")
        }
    }

    @Test func extractsVideoWithoutPoster() {
        let html = """
        <article>
            <video src="https://example.com/video.mp4"></video>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        let videoBlocks = blocks.filter { if case .video = $0 { return true }; return false }
        #expect(videoBlocks.count == 1)
        if case .video(_, let poster) = videoBlocks.first {
            #expect(poster == nil)
        }
    }

    @Test func mixedContentExtraction() {
        let html = """
        <article>
            <h2>Title of the Article Section</h2>
            <p>This is the introductory paragraph with enough text to pass the minimum length filter for extraction.</p>
            <table><thead><tr><th>Col1</th></tr></thead><tbody><tr><td>Val1</td></tr></tbody></table>
            <p>This is a middle paragraph that also contains enough characters to be extracted as a content block.</p>
            <iframe src="https://youtube.com/embed/xyz" height="400"></iframe>
            <p>This is the concluding paragraph of the article with sufficient length to pass the extraction threshold.</p>
        </article>
        """
        let blocks = extractor.extractStructuredContent(from: html)
        // Should contain heading, paragraphs, table, and embed in order
        #expect(blocks.count >= 5)
    }
}
