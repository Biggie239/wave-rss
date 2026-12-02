import SwiftUI
import SwiftData

struct CompletionScreen: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Environment(AppContainerRuntime.self) private var appContainerRuntime
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selectedCategories: Set<String>
    let userName: String
    let profileImageData: Data?
    let appleUserID: String?
    var skipCategorySeeding: Bool = false

    @State private var checkmarkScale: CGFloat = 1
    @State private var circleProgress: CGFloat = 0
    @State private var checkmarkProgress: CGFloat = 0
    @State private var burstOpacity: Double = 0
    @State private var burstScale: CGFloat = 0.5
    @State private var textOpacity: Double = 0
    @State private var tipsOpacity: Double = 0
    @State private var buttonOpacity: Double = 0
    @State private var buttonPulse: CGFloat = 1.0
    @State private var isSettingUp = false
    @State private var isSwitchingSyncRuntime = false
    @State private var showDeferredSyncInfo = false
    @ScaledMetric(relativeTo: .callout) private var tipIconWidth: CGFloat = 24

    let tips: [(icon: String, text: LocalizedStringResource)] = [
        ("hand.draw.fill", "Nach links wischen markiert als gelesen, nach rechts für Später lesen"),
        ("arrow.down.circle.fill", "Nach unten ziehen, um Feeds zu aktualisieren"),
        ("hand.tap.fill", "Artikel lange drücken für Schnellaktionen"),
        ("bolt.fill", "Auto-Extraktion pro Feed aktivieren für vollständige Artikel"),
    ]

    private var summaryContent: some View {
        VStack(spacing: 32) {
            // Animated checkmark
            ZStack {
                // Circle draws itself
                Circle()
                    .trim(from: 0, to: circleProgress)
                    .stroke(
                        LinearGradient(
                            colors: [.green, .mint],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round)
                    )
                    .frame(width: 100, height: 100)
                    .rotationEffect(.degrees(-90))

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.green, .mint],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                    .opacity(circleProgress >= 1.0 ? 1 : 0)
                    .scaleEffect(circleProgress >= 1.0 ? 1 : 0.5)
                    .shadow(color: .green.opacity(0.3), radius: 20, y: 5)

                // Checkmark draws as path
                CheckmarkShape()
                    .trim(from: 0, to: checkmarkProgress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .frame(width: 40, height: 40)

                // Particle burst
                ParticleEffectView(particleCount: 8, color: .green.opacity(0.5), maxSize: 4)
                    .frame(width: 160, height: 160)
                    .opacity(burstOpacity)
                    .scaleEffect(burstScale)
            }
            .scaleEffect(checkmarkScale)

            VStack(spacing: 8) {
                Text("Alles bereit!")
                    .font(.title.bold())

                if !selectedCategories.isEmpty {
                    Text("\(selectedCategories.count) Kategorien werden hinzugefügt")
                        .font(.callout)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                }
            }
            .opacity(textOpacity)

            // Quick Tips
            VStack(alignment: .leading, spacing: 12) {
                Text("Schnelltipps")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.textSecondary)

                ForEach(Array(tips.enumerated()), id: \.element.icon) { index, tip in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: tip.icon)
                            .font(.callout)
                            .foregroundStyle(DesignTokens.Colors.accent)
                            .frame(width: tipIconWidth)

                        Text(tip.text)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .opacity(tipsOpacity)
                    .offset(y: tipsOpacity > 0 ? 0 : 20)
                    .animation(
                        .spring(response: 0.5, dampingFraction: 0.7).delay(1.3 + Double(index) * 0.08),
                        value: tipsOpacity
                    )
                }
            }
            .padding()
            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(.white.opacity(0.2), lineWidth: 0.5)
            )
            .padding(.horizontal, 32)
            .opacity(tipsOpacity)
        }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 32) {
                // Short screens (iPhone SE, iPhone Duo cover display) scroll instead of truncating the tips.
                ViewThatFits(in: .vertical) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        summaryContent
                        Spacer(minLength: 0)
                    }
                    ScrollView {
                        summaryContent
                            .padding(.vertical, DesignTokens.Spacing.xl)
                    }
                }

                GlassButton(
                    isSettingUp ? String(localized: "Wird eingerichtet...") : String(localized: "Lesen starten"),
                    icon: isSettingUp ? nil : "arrow.right",
                    style: isSettingUp ? .disabled : .primary
                ) {
                    Task {
                        await completeOnboarding()
                    }
                }
                .scaleEffect(buttonPulse)
                .opacity(buttonOpacity)
                .padding(.horizontal, DesignTokens.Spacing.xxxxl)
                .padding(.bottom, DesignTokens.Spacing.lg)
            }

            if isSwitchingSyncRuntime {
                Color.black.opacity(0.18)
                    .ignoresSafeArea()

                VStack(spacing: DesignTokens.Spacing.md) {
                    ProgressView()
                        .scaleEffect(1.15)

                    Text(String(localized: "Synchronisierung wird aktiviert…"))
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                }
                .padding(DesignTokens.Spacing.xl)
                .glassCard()
                .padding(.horizontal, DesignTokens.Spacing.xxxxl)
            }
        }
        .onAppear {
            if reduceMotion {
                circleProgress = 1.0
                checkmarkProgress = 1.0
                textOpacity = 1.0
                tipsOpacity = 1.0
                buttonOpacity = 1.0
            } else {
                withAnimation(.easeInOut(duration: 0.6).delay(0.2)) {
                    circleProgress = 1.0
                }
                withAnimation(.easeInOut(duration: 0.4).delay(0.9)) {
                    checkmarkProgress = 1.0
                }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(1.2)) {
                    burstOpacity = 1.0
                    burstScale = 1.0
                }
                withAnimation(.easeOut(duration: 0.8).delay(2.0)) {
                    burstOpacity = 0
                }
                withAnimation(.easeOut(duration: 0.5).delay(1.0)) {
                    textOpacity = 1.0
                }
                withAnimation(.easeOut(duration: 0.5).delay(1.3)) {
                    tipsOpacity = 1.0
                }
                withAnimation(.easeOut(duration: 0.5).delay(1.5)) {
                    buttonOpacity = 1.0
                }
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true).delay(2.0)) {
                    buttonPulse = 1.03
                }
            }
        }
        .alert(String(localized: "Mit Apple verknüpft. Sync wird vorbereitet."), isPresented: $showDeferredSyncInfo) {
            Button("OK") {
                completeOnboardingState(in: appContainerRuntime.modelContainer.mainContext)
            }
        } message: {
            Text(String(localized: "Synchronisierung wird beim nächsten App-Start aktiviert."))
        }
    }

    private func completeOnboarding() async {
        isSettingUp = true

        let accountManager = AccountManager(modelContext: modelContext)
        do {
            _ = try accountManager.loadOrCreatePrimaryUser()

            // Apple link usually already happened on the profile screen.
            if let appleUserID,
               try accountManager.loadPrimaryUser()?.appleUserID == nil {
                _ = try accountManager.linkApple(userID: appleUserID, email: nil, fullName: nil)
            }

            // Push draft only when CloudKit still has no usable profile
            // (avoids LWW race with a card arriving just after splash timeout).
            try ReturningUserLinkCoordinator.applyOnboardingDraftIfCloudHasNone(
                name: userName,
                imageData: profileImageData,
                in: modelContext
            )

        } catch {
            // Continue onboarding completion even when optional setup steps fail.
        }

        var context = modelContext
        if UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) {
            isSwitchingSyncRuntime = true
            let activationManager = OnboardingSyncActivationManager()
            let activationResult = await activationManager.activateIfNeeded(reloader: appContainerRuntime)
            isSwitchingSyncRuntime = false

            if activationResult == .deferredToNextLaunch {
                showDeferredSyncInfo = true
                isSettingUp = false
                return
            }
            context = ReturningUserLinkCoordinator.liveContext(
                after: activationResult,
                original: modelContext,
                reloader: appContainerRuntime
            )
        }

        // Collect feed URLs before completing onboarding — fetching happens in background.
        // Skip when returning-user probe already found cloud data (F-002).
        var feedURLsToAdd: [URL] = []
        let existingFeedCount = (try? context.fetch(FetchDescriptor<RSSFeed>()))?.count ?? 0
        if !skipCategorySeeding, existingFeedCount == 0, !selectedCategories.isEmpty {
            for category in FeedRecommendationService.loadRecommendations() where selectedCategories.contains(category.name) {
                for feedInfo in category.feeds {
                    if let url = URL(string: feedInfo.url) {
                        feedURLsToAdd.append(url)
                    }
                }
            }
        }

        completeOnboardingState(in: context)
        isSettingUp = false

        // Fire-and-forget: add feeds in background after onboarding is complete
        if !feedURLsToAdd.isEmpty {
            let seeding = InitialFeedSeeding.shared
            seeding.begin()
            Task { [context] in
                let feedManager = FeedManager(modelContext: context)
                await seeding.run(urls: feedURLsToAdd) { url in
                    _ = try? await feedManager.addFeed(url: url)
                }
            }
        }
    }

    private func completeOnboardingState(in context: ModelContext) {
        let accountManager = AccountManager(modelContext: context)
        if let user = try? accountManager.loadOrCreatePrimaryUser() {
            user.hasCompletedOnboarding = true
            context.save(.userAction, "complete onboarding", center: saveFailures)
            // Empty Apple library: stop ContentView from re-probing forever.
            if user.appleUserID != nil {
                ReturningUserProbeManager.markFinishedWithoutRemoteLife(appleUserID: user.appleUserID)
            }
        }
    }
}

nonisolated struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.2, y: rect.height * 0.5))
        path.addLine(to: CGPoint(x: rect.width * 0.42, y: rect.height * 0.75))
        path.addLine(to: CGPoint(x: rect.width * 0.82, y: rect.height * 0.25))
        return path
    }
}
