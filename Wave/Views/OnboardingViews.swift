import SwiftUI
import SwiftData
import PhotosUI
import AuthenticationServices
import UIKit
import OSLog


// MARK: - Onboarding Progress Bar

struct OnboardingProgressBar: View {
    let currentPage: Int
    let totalPages: Int

    private var progress: CGFloat {
        CGFloat(currentPage + 1) / CGFloat(totalPages)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.15))
                    .frame(height: 2)

                Capsule()
                    .fill(DesignTokens.Colors.accent)
                    .frame(width: geo.size.width * progress, height: 2)
                    .animation(DesignTokens.Animation.spring, value: progress)
            }
        }
        .frame(height: 2)
        .padding(.horizontal, DesignTokens.Spacing.xxxxl)
    }
}

// MARK: - Onboarding Flow

struct OnboardingView: View {
    @Environment(OnboardingSession.self) private var session

    var body: some View {
        @Bindable var session = session
        let currentPage = session.currentPage
        ZStack {
            WaveBackground()

            VStack(spacing: 0) {
                OnboardingProgressBar(currentPage: currentPage, totalPages: 4)
                    .padding(.top, DesignTokens.Spacing.lg)

                Spacer(minLength: 0)
            }
            .zIndex(10)

            ZStack {
                switch currentPage {
                case 0:
                    OnboardingWelcomeScreen(currentPage: $session.currentPage)
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                case 1:
                    ProfileSetupScreen(
                        currentPage: $session.currentPage,
                        userName: $session.userName,
                        selectedPhoto: $session.selectedPhoto,
                        profileImageData: $session.profileImageData,
                        appleUserID: $session.appleUserID,
                        skipCategorySeeding: $session.skipCategorySeeding
                    )
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .offset(y: -30).combined(with: .opacity)
                    ))
                case 2:
                    QuickSetupScreen(
                        currentPage: $session.currentPage,
                        selectedCategories: $session.selectedCategories
                    )
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .scale(scale: 0.8).combined(with: .opacity)
                    ))
                case 3:
                    CompletionScreen(
                        selectedCategories: session.selectedCategories,
                        userName: session.userName,
                        profileImageData: session.profileImageData,
                        appleUserID: session.appleUserID,
                        skipCategorySeeding: session.skipCategorySeeding
                    )
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.8).combined(with: .opacity),
                        removal: .opacity
                    ))
                default:
                    EmptyView()
                }
            }
            .animation(DesignTokens.Animation.spring, value: currentPage)
        }
    }
}

struct OnboardingWelcomeScreen: View {
    @Binding var currentPage: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iconScale: CGFloat = 0.5
    @State private var iconOpacity: Double = 0
    @State private var textOpacity: Double = 0
    @State private var buttonOpacity: Double = 0
    @State private var buttonPulse: CGFloat = 1.0
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 42

    var body: some View {
        // Large text scrolls instead of truncating the title.
        ViewThatFits(in: .vertical) {
            pageContent
            ScrollView { pageContent }
        }
        .onAppear {
            if reduceMotion {
                iconScale = 1.0
                iconOpacity = 1.0
                textOpacity = 1.0
                buttonOpacity = 1.0
            } else {
                withAnimation(.spring(response: 0.8, dampingFraction: 0.6).delay(0.2)) {
                    iconScale = 1.0
                    iconOpacity = 1.0
                }
                withAnimation(.easeOut(duration: 0.6).delay(0.5)) {
                    textOpacity = 1.0
                }
                withAnimation(.easeOut(duration: 0.6).delay(0.8)) {
                    buttonOpacity = 1.0
                }
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true).delay(1.0)) {
                    buttonPulse = 1.03
                }
            }
        }
    }

    private var pageContent: some View {
        VStack(spacing: DesignTokens.Spacing.xxxxl) {
            Spacer()

            // Animated wave orb (visual continuity from splash)
            ZStack {
                ParticleEffectView(particleCount: 6, color: .orange.opacity(0.6), maxSize: 5)
                    .frame(width: 200, height: 200)

                // Outer glow
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.orange.opacity(0.3), .clear],
                            center: .center,
                            startRadius: 40,
                            endRadius: 100
                        )
                    )
                    .frame(width: 160, height: 160)

                // Glass orb with mini wave canvas inside
                Circle()
                    .frame(width: 120, height: 120)
                    .waveLiquidGlass(tier: .control, shape: Circle())
                    .overlay(
                        WaveCanvasView(
                            waveColors: [.orange.opacity(0.7), .orange.opacity(0.3), .white.opacity(0.1)],
                            amplitudes: [8, 5, 3],
                            frequencies: [2.0, 3.0, 4.0],
                            speeds: [1.0, 1.5, 2.0],
                            verticalOffset: 15
                        )
                        .clipShape(Circle())
                    )
                    .overlay(
                        Circle()
                            .stroke(.white.opacity(0.3), lineWidth: 1)
                    )
                    .shadow(DesignTokens.Shadow.heavy)

                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: DesignTokens.IconSize.xxxl))
                    .foregroundStyle(.white)
            }
            .scaleEffect(iconScale)
            .opacity(iconOpacity)

            VStack(spacing: DesignTokens.Spacing.md) {
                Text("Wave Reader")
                    .font(.system(size: titleSize, weight: .bold))
                    .multilineTextAlignment(.center)

                Text("Bleib informiert, stilvoll")
                    .font(.headline)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .opacity(textOpacity)

            Spacer()

            GlassButton(String(localized: "Los geht's"), icon: "arrow.right", style: .primary) {
                withAnimation(DesignTokens.Animation.spring) {
                    currentPage = 1
                }
            }
            .scaleEffect(buttonPulse)
            .opacity(buttonOpacity)
            .padding(.horizontal, DesignTokens.Spacing.xxxxl)
            .padding(.bottom, DesignTokens.Spacing.lg)
        }
    }
}

struct QuickSetupScreen: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    @ScaledMetric(relativeTo: .subheadline) private var selectionBadgeSize: CGFloat = 28
    @Binding var currentPage: Int
    @Binding var selectedCategories: Set<String>
    @State private var cardsAppeared = false
    @AppStorage(Constants.UserDefaultsKeys.recommendedFeedsIncludeEnglish) private var includesEnglishFeeds = false

    @State private var gridViewportHeight: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible()), count: count)
    }

    private var usesCompactCards: Bool {
        CategoryGridLayout.usesCompactCards(viewportHeight: gridViewportHeight)
    }

    private var categories: [FeedCategory] {
        FeedRecommendationService.loadRecommendations(includingEnglish: includesEnglishFeeds)
    }

    var body: some View {
        Group {
            // Large text scrolls as one page: the fixed header and footer
            // would otherwise truncate and squeeze the grid to one row.
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        categoryGrid
                        footer
                    }
                }
            } else {
                VStack(spacing: 24) {
                    header
                    ScrollView { categoryGrid }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { gridViewportHeight = $0 }
                    footer
                }
            }
        }
        .onAppear { cardsAppeared = true }
    }

    @ViewBuilder
    private var header: some View {
        VStack(spacing: 12) {
            Text("Was interessiert dich?")
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.sm)

            Text("Wähle Kategorien um mit beliebten Feeds zu starten")
                .font(.callout)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.xxxxl)
        }
        .padding(.top, DesignTokens.Spacing.xxxl)

        if !selectedCategories.isEmpty {
            Text(verbatim: "\(selectedCategories.count)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: selectionBadgeSize, height: selectionBadgeSize)
                .background(waveAccentFill, in: Circle())
                .contentTransition(.numericText())
                .animation(DesignTokens.Animation.spring, value: selectedCategories.count)
        }
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: columns, spacing: CategoryGridLayout.rowSpacing) {
            ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                CategoryCard(
                    category: category,
                    isSelected: selectedCategories.contains(category.name),
                    isCompact: usesCompactCards
                ) {
                    if selectedCategories.contains(category.name) {
                        selectedCategories.remove(category.name)
                    } else {
                        selectedCategories.insert(category.name)
                    }
                }
                .opacity(cardsAppeared ? 1 : 0)
                .offset(y: cardsAppeared ? 0 : 30)
                .animation(
                    .spring(response: 0.5, dampingFraction: 0.7).delay(Double(index) * 0.05),
                    value: cardsAppeared
                )
            }
        }
        .padding(.horizontal)
    }

    private var footer: some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            // Outside the scroll view: on short screens the grid does
            // not fit and the switch would sit below the fold.
            if FeedRecommendationService.offersEnglishAddition {
                EnglishFeedsToggle(isOn: $includesEnglishFeeds)
            }

            GlassButton(
                selectedCategories.isEmpty ? String(localized: "Weiter") : String(localized: "Weiter mit \(selectedCategories.count) Kategorien"),
                icon: "arrow.right",
                style: .primary
            ) {
                withAnimation(DesignTokens.Animation.spring) {
                    currentPage = 3 // Go to Completion
                }
            }

            Button {
                selectedCategories.removeAll()
                withAnimation(DesignTokens.Animation.spring) {
                    currentPage = 3 // Go to Completion
                }
            } label: {
                Text("Überspringen, ich füge selbst Feeds hinzu")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.Colors.accent)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.xxxxl)
        .padding(.bottom, DesignTokens.Spacing.lg)
    }
}

/// On short screens two full rows of category cards fill the scroll area
/// exactly, and the third row is hidden without any hint that the page
/// scrolls (B-040). Smaller cards keep part of the third row in view.
enum CategoryGridLayout {
    /// Height of a regular `CategoryCard` with a one-line name: 16 padding,
    /// 56 circle, 12, name, 12, count, 16 padding. Keep in step with the
    /// card when its regular metrics change; the estimate only decides when
    /// to switch, a wrong value costs the peek, not the layout.
    nonisolated static let regularRowHeight: CGFloat = 146
    nonisolated static let rowSpacing: CGFloat = 12
    /// How much of the third row has to show for it to read as "more below".
    nonisolated static let minimumPeek: CGFloat = 48

    nonisolated static func usesCompactCards(viewportHeight: CGFloat) -> Bool {
        // Unmeasured: keep the regular cards.
        guard viewportHeight > 0 else { return false }
        return viewportHeight < 2 * regularRowHeight + 2 * rowSpacing + minimumPeek
    }
}

struct CategoryCard: View {
    let category: FeedCategory
    let isSelected: Bool
    var isCompact = false
    let action: () -> Void
    @State private var isPressing = false

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.5)) {
                isPressing = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    isPressing = false
                }
            }
            action()
        } label: {
            VStack(spacing: isCompact ? 8 : 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: category.gradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: isCompact ? 44 : 56, height: isCompact ? 44 : 56)

                    Image(systemName: category.icon)
                        .font(.system(size: isCompact ? 20 : 24))
                        .foregroundStyle(.white)
                }

                Text(category.displayName)
                    .font(.subheadline.weight(.semibold))

                Text("\(category.feeds.count) Feeds")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, isCompact ? 12 : 16)
            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? DesignTokens.Colors.accent : .white.opacity(0.2), lineWidth: isSelected ? 2 : 0.5)
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(DesignTokens.Colors.accent)
                        .offset(x: -8, y: 8)
                }
            }
        }
        .scaleEffect(isPressing ? 1.05 : 1.0)
        .buttonStyle(.plain)
    }
}

@MainActor
struct ProfileSetupScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(AppContainerRuntime.self) private var appContainerRuntime
    @Binding var currentPage: Int
    @Binding var userName: String
    @Binding var selectedPhoto: PhotosPickerItem?
    @Binding var profileImageData: Data?
    @Binding var appleUserID: String?
    @Binding var skipCategorySeeding: Bool
    @State private var profileImage: Image?
    @State private var showNameInput = false
    @State private var tempUserName = ""
    @State private var showNameAlert = false
    @State private var showPhotoPicker = false
    @State private var dashPhase: CGFloat = 0
    @Environment(OnboardingSession.self) private var session
    @ScaledMetric(relativeTo: .callout) private var nameIconWidth: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSignedInWithApple: Bool {
        appleUserID != nil
    }

    // Kept in the session, not view state: the sync activation inside the
    // Apple restore remounts this screen, and the restore must still be
    // visible (and its result applied) on the new instance.
    private var nameFromApple: Bool {
        get { session.nameFromApple }
        nonmutating set { session.nameFromApple = newValue }
    }

    private var isProbingReturningUser: Bool {
        session.isProbingReturningUser
    }

    private var welcomeBackMessage: String? {
        session.welcomeBackMessage
    }

    private var appleSignInError: String? {
        get { session.appleSignInError }
        nonmutating set { session.appleSignInError = newValue }
    }

    var body: some View {
        // Short screens (e.g. iPhone Duo cover display) get the shorter copy instead of truncated text.
        ViewThatFits(in: .vertical) {
            pageContent(usesShortCopy: false)
            pageContent(usesShortCopy: true)
            ScrollView { pageContent(usesShortCopy: false) }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
        .overlay {
            if isProbingReturningUser {
                ReturningUserProbeOverlay(message: welcomeBackMessage)
            }
        }
        .onAppear {
            // A sync reload remounts this screen; the picked photo survives
            // in the session as data, so rebuild its preview once.
            if profileImage == nil, let profileImageData, let uiImage = UIImage(data: profileImageData) {
                profileImage = Image(uiImage: uiImage)
            }
        }
        .onChange(of: selectedPhoto) { _, newItem in
            Task { @MainActor in
                if let data = try? await newItem?.loadTransferable(type: Data.self) {
                    profileImageData = data
                    if let uiImage = UIImage(data: data) {
                        profileImage = Image(uiImage: uiImage)
                    }
                }
            }
        }
        .alert("Namen eingeben", isPresented: $showNameInput) {
            TextField("Dein Name", text: $tempUserName)
                .textInputAutocapitalization(.words)
            Button("Abbrechen", role: .cancel) {
                tempUserName = ""
            }
            Button("Speichern") {
                let newName = tempUserName.trimmingCharacters(in: .whitespacesAndNewlines)
                if newName != userName {
                    userName = newName
                    nameFromApple = false // User manually edited the name
                }
            }
        } message: {
            Text("Der Name ist erforderlich und wird in der App angezeigt.")
        }
        .alert("Name erforderlich", isPresented: $showNameAlert) {
            Button("OK") {
                tempUserName = userName
                showNameInput = true
            }
        } message: {
            Text("Bitte gib einen Namen ein, um fortzufahren")
        }
        .onAppear {
            if !reduceMotion {
                withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) {
                    dashPhase = 28
                }
            }
        }
    }

    private func pageContent(usesShortCopy: Bool) -> some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                Text("Wie darf ich dich nennen?")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DesignTokens.Spacing.sm)

                Group {
                    if usesShortCopy {
                        Text("Name und optional ein Foto", comment: "Short onboarding subtitle on the profile page, shown when the screen is too short for the two-line version.")
                    } else {
                        Text("Gib deinen Namen ein und\nrichte optional dein Foto ein")
                    }
                }
                    .font(.callout)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DesignTokens.Spacing.xxxxl)
            }
            .padding(.top, DesignTokens.Spacing.xxxl)

            Spacer()

            // Profile Photo
            Button {
                showPhotoPicker = true
            } label: {
                if let profileImage {
                    profileImage
                        .resizable()
                        .scaledToFill()
                        .frame(width: 120, height: 120)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 2))
                        .shadow(color: .black.opacity(0.2), radius: 10)
                        .accessibilityLabel(Text("Foto ändern", comment: "VoiceOver label of the onboarding profile photo button once a photo has been chosen."))
                } else {
                    ZStack {
                        // Animated dashed border
                        Circle()
                            .stroke(style: StrokeStyle(lineWidth: 2, dash: [8, 6], dashPhase: dashPhase))
                            .foregroundStyle(.white.opacity(0.4))
                            .frame(width: 124, height: 124)

                        Circle()
                            .frame(width: 120, height: 120)
                            .waveLiquidGlass(tier: .control, shape: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 2))
                            .shadow(color: .black.opacity(0.2), radius: 10)

                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 32))
                            // Sits inside the fixed photo circle.
                            Text("Foto hinzufügen")
                                .font(.caption2)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .buttonStyle(.plain)

            // Name + Apple Sign In card
            VStack(spacing: DesignTokens.Spacing.lg) {
                // Name Button (opens popup)
                Button {
                    tempUserName = userName
                    showNameInput = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.fill")
                            .font(.callout)
                            .foregroundStyle(DesignTokens.Colors.accent)
                            .frame(width: nameIconWidth)

                        VStack(alignment: .leading, spacing: 2) {
                            if userName.isEmpty {
                                Text("Name eingeben")
                                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                            } else {
                                Text(userName)
                                    .foregroundStyle(.primary)
                            }

                            if nameFromApple && !userName.isEmpty {
                                HStack(spacing: 4) {
                                    Image(systemName: "apple.logo")
                                        .font(.caption2)
                                    Text("von Apple ID")
                                        .font(.caption2)
                                }
                                .foregroundStyle(DesignTokens.Colors.textSecondary)
                            }
                        }

                        Spacer()

                        Image(systemName: "pencil")
                            .font(.subheadline)
                            .foregroundStyle(DesignTokens.Colors.accent)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }

                Divider()
                    .overlay(.white.opacity(0.1))

                // Sign in with Apple
                VStack(spacing: 8) {
                    if isSignedInWithApple {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Mit Apple verknüpft")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DesignTokens.Colors.textSecondary)
                        }
                    } else {
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.fullName, .email]
                        } onCompletion: { result in
                            handleAppleSignIn(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 50)
                        .cornerRadius(16)
                    }

                    if let appleSignInError {
                        Text(appleSignInError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Group {
                        if usesShortCopy {
                            Text("Synchronisiert Feeds und Ordner.", comment: "Short hint below the Sign in with Apple button in onboarding, shown when the screen is too short for the full sentence.")
                        } else {
                            Text("Mit Apple verknüpfen aktiviert Feed- und Ordner-Sync über deine Geräte.")
                        }
                    }
                        .font(.caption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(DesignTokens.Spacing.xl)
            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 20))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(.white.opacity(0.2), lineWidth: 0.5)
            )
            .padding(.horizontal, DesignTokens.Spacing.xxxl)

            Spacer()

            VStack(spacing: DesignTokens.Spacing.md) {
                GlassButton(String(localized: "Weiter"), icon: "arrow.right", style: .primary) {
                    if userName.isEmpty {
                        showNameAlert = true
                    } else {
                        withAnimation(DesignTokens.Animation.spring) {
                            currentPage = 2 // Go to Quick Setup
                        }
                    }
                }
                .disabled(isProbingReturningUser)
            }
            .padding(.horizontal, DesignTokens.Spacing.xxxxl)
            .padding(.bottom, DesignTokens.Spacing.lg)
        }
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
                appleUserID = appleIDCredential.user

                // Extract name from credential (only available on first sign-in)
                if let fullName = appleIDCredential.fullName {
                    let extractedName = [fullName.givenName, fullName.familyName]
                        .compactMap { $0 }
                        .joined(separator: " ")

                    if !extractedName.isEmpty {
                        userName = extractedName
                        nameFromApple = true
                    }
                }

                appleSignInError = nil
                Task { @MainActor in
                    await restoreAfterAppleLink(
                        userID: appleIDCredential.user,
                        email: appleIDCredential.email,
                        fullName: appleIDCredential.fullName
                    )
                }
            }
        case .failure(let error):
            if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                appleSignInError = error.localizedDescription
            }
        }
    }

    /// Apple link + returning-user restore via shared coordinator (pull before push).
    private func restoreAfterAppleLink(
        userID: String,
        email: String?,
        fullName: PersonNameComponents?
    ) async {
        // The restore outlives this view: its sync activation remounts the
        // screen. Results therefore land in the session, never in view state.
        await session.runAppleRestore { [modelContext, appContainerRuntime] in
            await ReturningUserLinkCoordinator.linkAndRestore(
                userID: userID,
                email: email,
                fullName: fullName,
                modelContext: modelContext,
                reloader: appContainerRuntime
            )
        } saveDraftAfterAdoption: { [appContainerRuntime] name, imageData in
            // Live container: the restore may have swapped it in-session.
            do {
                try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
                    name: name,
                    imageData: imageData,
                    in: appContainerRuntime.modelContainer.mainContext
                )
            } catch {
                Logger.auth.error("Saving onboarding draft after adoption failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
