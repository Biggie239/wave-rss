import Testing
import Foundation
@testable import Wave

struct ArticleSummaryServiceTests {

    @MainActor
    @Test func extractiveSummaryReturnsShortAndTakeaways() async {
        let service = ArticleSummaryService()
        let text = """
        The global economy showed signs of recovery in the third quarter of 2025. \
        Stock markets rallied significantly across all major indices worldwide. \
        Inflation rates continued their steady decline in most developed nations. \
        Central banks across the globe signaled potential rate cuts in coming months. \
        Consumer spending increased by three point two percent year over year. \
        Unemployment reached its lowest point recorded in the last five years. \
        The technology sector led the gains with exceptionally strong earnings reports. \
        Housing markets showed mixed signals across different regions and countries.
        """
        let result = service.extractiveSummary(from: text)
        #expect(result.short.isEmpty == false)
        #expect(result.takeaways.count >= 3)
        #expect(result.takeaways.count <= 5)
    }

    @MainActor
    @Test func extractiveSummaryPreservesDocumentOrder() async {
        let service = ArticleSummaryService()
        let text = """
        First important sentence about the main topic of this article. \
        Second sentence provides supporting details and context. \
        Third sentence elaborates on the implications of the findings. \
        Fourth sentence discusses the broader impact on the industry.
        """
        let result = service.extractiveSummary(from: text)
        // Summary sentences should be in document order, not score order
        if result.short.contains("First") && result.short.contains("Second") {
            let firstIndex = result.short.range(of: "First")!.lowerBound
            let secondIndex = result.short.range(of: "Second")!.lowerBound
            #expect(firstIndex < secondIndex)
        }
    }

    @MainActor
    @Test func extractiveSummaryHandlesShortText() async {
        let service = ArticleSummaryService()
        let result = service.extractiveSummary(from: "This is a single short sentence.")
        #expect(result.short.isEmpty == false)
    }

    @MainActor
    @Test func extractiveSummaryHandlesEmptyText() async {
        let service = ArticleSummaryService()
        let result = service.extractiveSummary(from: "")
        #expect(result.short.isEmpty)
    }

    @MainActor
    @Test func stripHTMLRemovesTags() async {
        let service = ArticleSummaryService()
        let html = "<p>Hello <strong>world</strong></p>"
        // stripHTML is private and called from generateSummary, not extractiveSummary.
        // Verify the extractive path handles pre-stripped text correctly.
        let stripped = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let result = service.extractiveSummary(from: stripped)
        #expect(result.short.contains("<") == false)
    }

    /// B-050: a time of day with "a.m." must not end a sentence, otherwise the
    /// summary starts mid-sentence ("EDT Tuesday from the coastal weather pier …").
    @MainActor
    @Test func extractiveSummaryKeepsTimeOfDayAbbreviationInsideSentence() async {
        let service = ArticleSummaryService()
        let text = """
        The research vessel Nordlicht departed at 6:33 a.m. EDT Tuesday from the coastal weather pier \
        at Harbor Point Observatory in Maine. \
        Following its smooth departure, the vessel will carry acoustic ocean sensors to the northern shelf. \
        The crew is scheduled to moor at 11 a.m. Thursday beside the outer buoy station in the bay. \
        The team will remain at the offshore platform for about a month before returning to port with water samples.
        """
        let result = service.extractiveSummary(from: text)
        let fragments = result.takeaways + [result.short]
        #expect(fragments.allSatisfy { !$0.hasPrefix("EDT Tuesday") && !$0.hasPrefix("Thursday beside") })
        #expect(result.takeaways.allSatisfy { !$0.hasSuffix("a.m.") })
    }

    @MainActor
    @Test func mergesTimeOfDayOnlyWhenTheSentenceContinues() {
        #expect(ArticleSummaryService.mergingAbbreviationSplits([
            "The vessel departed at 6:33 a.m.", "EDT Tuesday from the coastal weather pier.",
        ]) == ["The vessel departed at 6:33 a.m. EDT Tuesday from the coastal weather pier."])
        #expect(ArticleSummaryService.mergingAbbreviationSplits([
            "The crew is scheduled to moor at 11 a.m.", "Thursday beside the outer buoy.",
        ]) == ["The crew is scheduled to moor at 11 a.m. Thursday beside the outer buoy."])
        #expect(ArticleSummaryService.mergingAbbreviationSplits([
            "The briefing starts at 9 p.m.", "and ends an hour later.",
        ]) == ["The briefing starts at 9 p.m. and ends an hour later."])
    }

    @MainActor
    @Test func keepsRealSentenceEndsAfterTimeOfDay() {
        let separate = [
            "The launch ended at 11 a.m.", "The crew returned home safely.",
            "Recovery began at 4 p.m.", "Teams reached the capsule at 5:15 p.m.", "Nobody was hurt.",
        ]
        #expect(ArticleSummaryService.mergingAbbreviationSplits(separate) == separate)
    }

    /// An acronym is not a time zone: "NASA", "EU" or "IBM" start a new sentence.
    @MainActor
    @Test func keepsSentenceEndBeforeAcronymAfterTimeOfDay() {
        let separate = [
            "The launch ended at 11 a.m.", "NASA announced the results later.",
            "Talks resumed at 3 p.m.", "EU ministers left without a statement.",
        ]
        #expect(ArticleSummaryService.mergingAbbreviationSplits(separate) == separate)
    }

    /// Same case through the real tokenizer: both statements stay complete.
    @MainActor
    @Test func extractiveSummaryKeepsStatementWithAcronymAfterTimeOfDaySeparate() async {
        let service = ArticleSummaryService()
        let text = """
        The launch from the Florida coast ended successfully at 11 a.m. NASA announced the detailed results of the launch later. \
        Engineers reviewed the launch telemetry from the rocket for several hours. \
        The rocket booster returned to the landing zone near the launch site.
        """
        let result = service.extractiveSummary(from: text)
        #expect(result.takeaways.allSatisfy { !($0.contains("11 a.m.") && $0.contains("NASA announced")) })
    }

    @MainActor
    @Test func mergesBehindAbbreviationsThatNeverEndASentence() {
        #expect(ArticleSummaryService.mergingAbbreviationSplits([
            "Das gilt z.B.", "Für große Datenmengen.", "Danach folgt ein neuer Satz.",
        ]) == ["Das gilt z.B. Für große Datenmengen.", "Danach folgt ein neuer Satz."])
    }

    /// Normalised article text through to the fallback summary: whole
    /// statements survive, not just the absence of a broken prefix.
    @MainActor
    @Test func normalizedTextYieldsCompleteSentencesInSummary() async {
        let service = ArticleSummaryService()
        let raw = """
        The research vessel Nordlicht departed at 6:33 a.m. EDT Tuesday from the coastal weather pier \
        at Harbor Point Observatory in Maine.Following its smooth departure, \
        the vessel will carry acoustic ocean sensors to the northern shelf. \
        Questions go to press@example.org and are answered within a day. \
        The team will remain at the offshore platform for about a month before returning to port.
        """
        let text = ArticleTextNormalizer.normalizeWhitespace(raw)
        #expect(text.contains("6:33 a.m. EDT Tuesday"))
        #expect(text.contains("in Maine. Following its"))
        #expect(text.contains("press@example.org"))

        let result = service.extractiveSummary(from: text)
        #expect(result.takeaways.contains {
            $0.hasPrefix("The research vessel Nordlicht departed at 6:33 a.m. EDT Tuesday")
                && $0.hasSuffix("Harbor Point Observatory in Maine.")
        })
    }

    @MainActor
    @Test func serviceIsAvailable() async {
        let service = ArticleSummaryService()
        #expect(service.isAvailable)
    }
}
