import AppIntents
import Testing
@testable import Wave

/// Where each intent runs is a promise to Siri and Shortcuts: only translation
/// and opening an article may pull Wave forward: both need a live view.
@Suite("Intent execution modes", .tags(.intents))
struct IntentExecutionModeTests {
    @Test("Translation and opening bring the app forward before perform() runs")
    func openingIntentsRunInForeground() {
        #expect(TranslateArticleIntent.supportedModes == .foreground)
        #expect(OpenArticleIntent.supportedModes == .foreground)
    }

    @Test("Every other intent stays in the background")
    func otherIntentsRunInBackground() {
        #expect(ShowUnreadIntent.supportedModes == .background)
        #expect(AddFeedIntent.supportedModes == .background)
        #expect(SaveArticleIntent.supportedModes == .background)
        #expect(MarkAsReadIntent.supportedModes == .background)
        #expect(SummarizeArticleIntent.supportedModes == .background)
        #expect(ArticleTitleAndLinkIntent.supportedModes == .background)
    }
}
