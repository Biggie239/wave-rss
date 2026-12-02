import SwiftUI
import SwiftData

/// User-triggered actions lifted out of `ReaderView` per the
/// audit's "ReaderView weiter zerlegen" recommendation. Owns the
/// download / extract-summary / share / copy-link interactions —
/// each one updates @State for toast/animation feedback then
/// returns.
///
/// Same-module extension: `@State` properties of the parent
/// `ReaderView` are reachable here.
extension ReaderView {

    // MARK: - Offline download

    /// Download the article's full content + cached image via
    /// `OfflineManager`. Drives the toast banner via
    /// `showDownloadToast` + `downloadToastMessage`.
    func downloadArticle() async {
        guard let offlineManager else { return }

        isDownloading = true

        do {
            try await offlineManager.downloadArticle(article)
            await MainActor.run {
                downloadToastMessage = "Artikel gespeichert"
                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                    showDownloadToast = true
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } catch {
            await MainActor.run {
                downloadToastMessage = "Download fehlgeschlagen"
                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                    showDownloadToast = true
                }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }

        isDownloading = false

        // Auto-hide toast after 2 seconds
        try? await Task.sleep(for: .seconds(2))
        await MainActor.run {
            withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                showDownloadToast = false
            }
        }
    }

    // MARK: - Tab bar visibility

    /// Reader hides the tab bar to maximise reading area; toggling
    /// it back on dismisses the immersive mode.
    func setTabBarVisibility(_ isVisible: Bool) {
        guard isTabBarVisible.wrappedValue != isVisible else { return }

        withAnimation(DesignTokens.LiquidGlass.tabBarAnimation) {
            isTabBarVisible.wrappedValue = isVisible
        }
    }

    // MARK: - AI summary generation

    /// On-device AI summary generation via `ArticleSummaryService`.
    /// Skips when `article.hasSummary` is true unless `forceRetry`
    /// is set; instantiates `FeedManager` lazily if it's not
    /// already wired up; surfaces a fallback message via
    /// `summaryErrorMessage` on any thrown error.
    func generateSummaryIfNeeded(forceRetry: Bool = false) async {
        if isGeneratingSummary {
            return
        }

        if !forceRetry && article.hasSummary {
            return
        }

        if !forceRetry, let existingErrorMessage = summaryErrorMessage, !existingErrorMessage.isEmpty {
            summaryErrorMessage = nil
        }

        if forceRetry {
            summaryErrorMessage = nil
        }

        if feedManager == nil {
            feedManager = FeedManager(modelContext: modelContext)
        }
        guard let feedManager else { return }

        isGeneratingSummary = true

        do {
            // NOTE: CurrentContainerArticleSummarizer (Intents) mirrors this
            // extract/persist sequence — keep both in sync when changing logic here.
            if article.fullContent == nil || article.fullContent?.isEmpty == true {
                try await feedManager.extractFullContent(for: article)
            }

            let service = ArticleSummaryService()
            let result = try await service.generateSummary(for: article)
            article.aiSummaryShort = result.short
            article.setKeyTakeaways(result.takeaways)
            article.aiSummaryGeneratedAt = Date()
            summaryErrorMessage = nil
            try modelContext.save()
        } catch {
            summaryErrorMessage = String(localized: "Zusammenfassung fehlgeschlagen")
        }

        isGeneratingSummary = false
    }

    // MARK: - Summary card toggle

    /// Reveals or hides the AI-summary card; on reveal also kicks
    /// off `generateSummaryIfNeeded` so the card has content to
    /// show by the time the animation completes.
    func toggleSummaryCard() {
        let shouldShow = !showSummaryCard
        withAnimation(DesignTokens.Animation.spring) {
            showSummaryCard = shouldShow
        }
        if shouldShow {
            Task { await generateSummaryIfNeeded() }
        }
    }

    // MARK: - Translation intent route

    /// Checks `IntentRouteCenter.shared` for a pending translate route
    /// that matches this article. If found, consumes it (clears the route)
    /// and triggers the system translation sheet.
    ///
    /// Called from `.onAppear` **and** `.onChange(of: routeCenter.pendingArticleRoute)`
    /// so it works both when the article is freshly pushed onto the stack
    /// and when it was already on screen when the intent fired.
    ///
    /// Limitation: if the app is backgrounded mid-navigation and the route
    /// arrives before ReaderView appears, the `.onAppear` call will catch
    /// it on resume. The `.onChange` path handles the already-visible case.
    func consumeTranslationRouteIfNeeded() {
        guard TranslateArticleIntent.consumeRoute(for: article.id, center: routeCenter) else { return }
        showTranslation = true
    }

    // MARK: - Copy article link

    /// Copy the article's source URL to the clipboard, shows the
    /// "Link kopiert" toast, and auto-hides after 2 seconds.
    func copyArticleLink() {
        UIPasteboard.general.url = article.url
        downloadToastMessage = String(localized: "Link kopiert")
        withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
            showDownloadToast = true
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run {
                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                    showDownloadToast = false
                }
            }
        }
    }
}
