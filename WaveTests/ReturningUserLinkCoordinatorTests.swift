import Foundation
import SwiftData
import Testing
import UIKit
@testable import Wave

@MainActor
struct ReturningUserLinkCoordinatorTests {
    private final class FakeRuntime: AppContainerProviding {
        var modelContainer: ModelContainer

        init(modelContainer: ModelContainer) {
            self.modelContainer = modelContainer
        }

        func reloadForCurrentPolicy() {}
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: RSSFeed.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    /// Regression: build 22 crashed in `ModelContext.container` after signing
    /// in with Apple, because the replaced container had already been released.
    @Test func contextIsUsableAfterTheOldContainerIsGone() throws {
        let staleContext = try makeContainer().mainContext
        let runtime = FakeRuntime(modelContainer: try makeContainer())

        let context = ReturningUserLinkCoordinator.liveContext(
            after: .activatedInSession,
            original: staleContext,
            reloader: runtime
        )

        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).isEmpty)
    }

    @Test func withoutAReloadTheCallersContextStays() throws {
        let container = try makeContainer()
        let original = ModelContext(container)
        let runtime = FakeRuntime(modelContainer: try makeContainer())

        let context = ReturningUserLinkCoordinator.liveContext(
            after: .notNeeded,
            original: original,
            reloader: runtime
        )

        #expect(context === original)
    }
}

extension ProcessGlobalUserDefaultsTests {
    /// Runs the real entry points against a file store. The reload swaps the
    /// container and releases the old one, exactly as `AppContainerRuntime` does.
    @MainActor
    struct ReturningUserLinkEntryTests {
        private final class ReloadingRuntime: AppContainerProviding {
            var modelContainer: ModelContainer
            private let makeContainer: () throws -> ModelContainer

            init(makeContainer: @escaping () throws -> ModelContainer) throws {
                self.makeContainer = makeContainer
                modelContainer = try makeContainer()
            }

            func reloadForCurrentPolicy() throws {
                modelContainer = try makeContainer()
            }
        }

        private static let keys = [
            Constants.UserDefaultsKeys.syncPolicyRestartRequired,
            Constants.UserDefaultsKeys.useICloudSync,
            Constants.UserDefaultsKeys.appleAccountLinked,
        ]

        private func withRestartRequired(_ body: () async throws -> Void) async throws {
            let defaults = UserDefaults.standard
            let saved = Self.keys.map { defaults.object(forKey: $0) }
            defer {
                for (key, value) in zip(Self.keys, saved) {
                    defaults.set(value, forKey: key)
                }
            }
            defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            try await body()
        }

        private func makeRuntime() throws -> ReloadingRuntime {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("link-\(UUID().uuidString).store")
            let schema = Schema([
                User.self, RSSFeed.self, Folder.self, Article.self, FeedLocalState.self,
                ReadingProgress.self, ReadingProfile.self, ReadingStats.self, SyncedProfile.self,
            ])
            return try ReloadingRuntime {
                try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
                )
            }
        }

        /// A synced feed counts as remote life, so the probe adopts at once.
        private func seedRemoteFeed(in context: ModelContext) throws {
            context.insert(RSSFeed(title: "Synced", url: URL(string: "https://example.com/feed")!))
            try context.save()
        }

        @Test func onboardingLinkSurvivesTheContainerSwap() async throws {
            try await withRestartRequired {
                let appleID = "apple.link.\(UUID().uuidString)"
                let runtime = try makeRuntime()
                let context = runtime.modelContainer.mainContext
                try seedRemoteFeed(in: context)

                let outcome = await ReturningUserLinkCoordinator.linkAndRestore(
                    userID: appleID,
                    email: "reader@example.com",
                    fullName: nil,
                    modelContext: context,
                    reloader: runtime
                )

                #expect(outcome == .adoptedReturningUser)
                let users = try runtime.modelContainer.mainContext.fetch(FetchDescriptor<User>())
                #expect(users.first?.appleUserID == appleID)
                #expect(users.first?.email == "reader@example.com")
                #expect(users.first?.hasCompletedOnboarding == true)
            }
        }

        /// Device report (Build 26): name typed, Apple sign-in, adoption,
        /// still „Reader“. Runs the real session + coordinator + save closure
        /// across the container swap, then reopens the store like a relaunch.
        @Test func adoptedDraftNameSurvivesSwapAndRelaunch() async throws {
            try await withRestartRequired {
                let appleID = "apple.draft.\(UUID().uuidString)"
                let runtime = try makeRuntime()
                let context = runtime.modelContainer.mainContext
                try seedRemoteFeed(in: context)

                let session = OnboardingSession()
                session.currentPage = 1
                session.userName = "Ada"

                await session.runAppleRestore {
                    await ReturningUserLinkCoordinator.linkAndRestore(
                        userID: appleID,
                        email: nil,
                        fullName: nil,
                        modelContext: context,
                        reloader: runtime
                    )
                } saveDraftAfterAdoption: { name, imageData in
                    try? ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
                        name: name,
                        imageData: imageData,
                        in: runtime.modelContainer.mainContext
                    )
                }

                let live = try AccountManager(modelContext: runtime.modelContainer.mainContext).loadPrimaryUser()
                #expect(live?.displayName == "Ada")

                try runtime.reloadForCurrentPolicy()
                let relaunched = runtime.modelContainer.mainContext
                _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: relaunched)
                let users = try relaunched.fetch(FetchDescriptor<User>())
                #expect(users.count == 1)
                #expect(AccountManager.primaryUser(from: users)?.displayName == "Ada")
            }
        }

        @Test func settingsLinkSurvivesTheContainerSwap() async throws {
            try await withRestartRequired {
                let appleID = "apple.settings.\(UUID().uuidString)"
                let runtime = try makeRuntime()
                let context = runtime.modelContainer.mainContext
                let user = User(email: "reader@example.com", displayName: "Reader")
                user.appleUserID = appleID
                context.insert(user)
                try seedRemoteFeed(in: context)

                let outcome = await ReturningUserLinkCoordinator.activateAndAdoptIfPossible(
                    appleUserID: appleID,
                    modelContext: context,
                    reloader: runtime
                )

                #expect(outcome == .adoptedReturningUser)
            }
        }
    }
}

/// Device report (Build 25): a returning user typed a name and photo, signed
/// in with Apple, got „Willkommen zurück“ and ended up as „Reader“ without a
/// photo. Adoption skipped the finish screen, the only place that saved them.
@MainActor
struct OnboardingDraftAdoptionTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func insertLinkedPlaceholderUser(in context: ModelContext) throws -> User {
        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.1"
        user.hasCompletedOnboarding = true
        context.insert(user)
        try context.save()
        return user
    }

    private func pngData() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    @Test func adoptionPushesTheDraftAsProvisional() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)

        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "  Ada  ",
            imageData: pngData(),
            in: context
        )

        #expect(user.displayName == "Ada")
        #expect(user.profileImageData?.isEmpty == false)
        // On iCloud at once (reinstall restores it), but only with the
        // provisional stamp and without local anchors: a real card still wins.
        let card = try #require(try context.fetch(FetchDescriptor<SyncedProfile>()).first)
        #expect(card.displayName == "Ada")
        #expect(card.nameUpdatedAt == ProfileSyncService.provisionalStamp)
        #expect(card.profileImageData?.isEmpty == false)
        #expect(card.imageUpdatedAt == ProfileSyncService.provisionalStamp)
        #expect(user.cloudNameAppliedAt == Date(timeIntervalSince1970: 0))
        #expect(user.cloudImageAppliedAt == Date(timeIntervalSince1970: 0))
        #expect(user.nameIsProvisional)
        #expect(user.imageIsProvisional)
    }

    /// Re-review P1: editing one field must not publish the other,
    /// still provisional field.
    @Test func editingTheNameKeepsThePhotoProvisional() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )

        try AccountManager(modelContext: context).updateProfile(name: "Ada L.", imageData: nil)

        let pushed = try #require(try context.fetch(FetchDescriptor<SyncedProfile>()).first)
        #expect(pushed.displayName == "Ada L.")
        #expect(pushed.nameUpdatedAt > ProfileSyncService.provisionalStamp)
        #expect(pushed.imageUpdatedAt == ProfileSyncService.provisionalStamp)
        #expect(user.imageIsProvisional)

        // The real card, older than the edit, still owns the photo.
        let cardImage = Data([0xCA, 0xFE])
        let card = SyncedProfile(appleUserID: "apple.1")
        card.profileImageData = cardImage
        card.imageUpdatedAt = Date().addingTimeInterval(-7 * 24 * 3600)
        context.insert(card)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.profileImageData == cardImage)
        #expect(!user.imageIsProvisional)
        #expect(user.displayName == "Ada L.")
    }

    enum CardImageState: CaseIterable { case bytes, cleared }

    /// Review 3 P2: a single-field edit pushes a partial card; an older real
    /// card with epoch field stamps then meets it as a duplicate. Its image
    /// state must survive the merge and replace the provisional photo.
    @Test(arguments: CardImageState.allCases)
    func olderEpochCardKeepsItsImageAfterANameEdit(state: CardImageState) throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )
        try AccountManager(modelContext: context).updateProfile(name: "Ada L.", imageData: nil)

        let cardImage = Data([0xCA, 0xFE])
        let card = SyncedProfile(appleUserID: "apple.1")
        if state == .bytes { card.profileImageData = cardImage } else { card.imageCleared = true }
        card.updatedAt = Date().addingTimeInterval(-7 * 24 * 3600)
        context.insert(card)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        let expectedImage: Data? = state == .bytes ? cardImage : nil
        #expect(user.displayName == "Ada L.")
        #expect(user.profileImageData == expectedImage)
        #expect(!user.imageIsProvisional)
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(cards.count == 1)
        #expect(cards.first?.displayName == "Ada L.")
        #expect(cards.first?.profileImageData == expectedImage)
        #expect(cards.first?.imageCleared == (state == .cleared))
    }

    /// Same merge, other direction: a photo edit must not erase an older
    /// card's epoch-stamped real name.
    @Test func olderEpochCardKeepsItsNameAfterAPhotoEdit() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: nil,
            in: context
        )
        try AccountManager(modelContext: context).updateProfile(name: nil, imageData: pngData())

        let card = SyncedProfile(appleUserID: "apple.1")
        card.displayName = "Alex"
        card.updatedAt = Date().addingTimeInterval(-7 * 24 * 3600)
        context.insert(card)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Alex")
        #expect(!user.nameIsProvisional)
        #expect(user.profileImageData?.isEmpty == false)
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(cards.count == 1)
        #expect(cards.first?.displayName == "Alex")
        #expect(cards.first?.profileImageData?.isEmpty == false)
    }

    @Test func savingTheProvisionalNameUnchangedKeepsItProvisional() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: nil,
            in: context
        )

        try AccountManager(modelContext: context).updateProfile(name: " Ada ", imageData: nil)

        #expect(user.nameIsProvisional)
        let card = try #require(try context.fetch(FetchDescriptor<SyncedProfile>()).first)
        #expect(card.nameUpdatedAt == ProfileSyncService.provisionalStamp)
    }

    /// User request: a draft pushed on adoption comes back after a reinstall
    /// without typing it again, and stays replaceable by a real card.
    @Test func reinstallRestoresTheProvisionalDraft() throws {
        let context = try makeContext()
        let card = SyncedProfile(appleUserID: "apple.1")
        card.displayName = "Ada"
        card.nameUpdatedAt = ProfileSyncService.provisionalStamp
        card.profileImageData = Data([0x7])
        card.imageUpdatedAt = ProfileSyncService.provisionalStamp
        context.insert(card)
        let user = try insertLinkedPlaceholderUser(in: context)

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Ada")
        #expect(user.profileImageData == Data([0x7]))
        #expect(user.nameIsProvisional)
        #expect(user.imageIsProvisional)
        #expect(try ProfileSyncService.hasUsableCloudProfile(appleUserID: "apple.1", in: context))
    }

    /// A provisional draft from another device never beats a real name.
    @Test func provisionalCardNeverReplacesARealLocalName() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try AccountManager(modelContext: context).updateProfile(name: "Alex", imageData: nil)
        let draftCard = SyncedProfile(appleUserID: "apple.1")
        draftCard.displayName = "Ada"
        draftCard.nameUpdatedAt = ProfileSyncService.provisionalStamp
        draftCard.updatedAt = Date().addingTimeInterval(60)
        context.insert(draftCard)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Alex")
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(cards.count == 1)
        #expect(cards.first?.displayName == "Alex")
    }

    /// PR #162 review P2: a real local value saved before the Apple link
    /// (no cloud anchors yet) beats another device's draft card.
    @Test func provisionalCardNeverReplacesAnUnsyncedRealProfile() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        let localImage = Data([0x1, 0x2])
        user.displayName = "Alex"
        user.profileImageData = localImage
        let draftCard = SyncedProfile(appleUserID: "apple.1")
        draftCard.displayName = "Ada"
        draftCard.nameUpdatedAt = ProfileSyncService.provisionalStamp
        draftCard.profileImageData = Data([0x7])
        draftCard.imageUpdatedAt = ProfileSyncService.provisionalStamp
        context.insert(draftCard)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Alex")
        #expect(user.profileImageData == localImage)
        #expect(!user.nameIsProvisional)
        #expect(!user.imageIsProvisional)
    }

    /// PR #162 review P2: picking the same photo again confirms it, so an
    /// older real removal arriving afterwards no longer wins.
    @Test func confirmingTheSamePhotoLiftsTheProvisionalStamp() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        let photo = pngData()
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "",
            imageData: photo,
            in: context
        )

        try AccountManager(modelContext: context).updateProfile(name: nil, imageData: photo)

        let card = try #require(try context.fetch(FetchDescriptor<SyncedProfile>()).first)
        #expect(card.imageUpdatedAt > ProfileSyncService.provisionalStamp)
        #expect(!user.imageIsProvisional)

        let olderRemoval = SyncedProfile(appleUserID: "apple.1")
        olderRemoval.imageCleared = true
        olderRemoval.imageUpdatedAt = Date().addingTimeInterval(-7 * 24 * 3600)
        olderRemoval.updatedAt = olderRemoval.imageUpdatedAt
        context.insert(olderRemoval)
        try context.save()
        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.profileImageData?.isEmpty == false)
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(cards.count == 1)
        #expect(cards.first?.imageCleared == false)
    }

    /// Same for a name: a deliberate change to text that matches another
    /// device's draft card turns that card name real.
    @Test func confirmedNameMatchingADraftCardBecomesReal() throws {
        let context = try makeContext()
        _ = try insertLinkedPlaceholderUser(in: context)
        let draftCard = SyncedProfile(appleUserID: "apple.1")
        draftCard.displayName = "Bob"
        draftCard.nameUpdatedAt = ProfileSyncService.provisionalStamp
        context.insert(draftCard)
        try context.save()

        try AccountManager(modelContext: context).updateProfile(name: "Bob", imageData: nil)

        #expect(draftCard.nameUpdatedAt > ProfileSyncService.provisionalStamp)
    }

    /// Re-review P2: a removal already applied from the cloud is a decided
    /// state, not an empty slot for the draft.
    @Test func appliedCloudRemovalKeepsThePhotoEmpty() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        let card = SyncedProfile(appleUserID: "apple.1")
        card.imageCleared = true
        card.imageUpdatedAt = Date()
        context.insert(card)
        try context.save()
        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )
        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.profileImageData == nil)
        #expect(!user.imageIsProvisional)
    }

    /// Re-review P2: cards can carry the epoch default timestamps; they still
    /// replace provisional fields.
    @Test(arguments: [false, true])
    func epochCardReplacesTheProvisionalProfile(cardClearsImage: Bool) throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )

        let cardImage = Data([0xCA, 0xFE])
        let card = SyncedProfile(appleUserID: "apple.1")
        card.displayName = "Alex"
        if cardClearsImage {
            card.imageCleared = true
        } else {
            card.profileImageData = cardImage
        }
        context.insert(card)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Alex")
        #expect(user.profileImageData == (cardClearsImage ? nil : cardImage))
        #expect(!user.nameIsProvisional)
        #expect(!user.imageIsProvisional)
    }

    /// Review P1: adoption can win on a feed before the profile card syncs.
    /// The card that arrives afterwards is older than the draft, yet it is the
    /// person's real profile and must replace the fallback, locally and in
    /// the cloud.
    @Test func realCardArrivingAfterAdoptionReplacesTheFallback() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )

        let cardImage = Data([0xCA, 0xFE])
        let lastWeek = Date().addingTimeInterval(-7 * 24 * 3600)
        let card = SyncedProfile(appleUserID: "apple.1")
        card.displayName = "Alex"
        card.nameUpdatedAt = lastWeek
        card.profileImageData = cardImage
        card.imageUpdatedAt = lastWeek
        context.insert(card)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        #expect(user.displayName == "Alex")
        #expect(user.profileImageData == cardImage)
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(cards.count == 1)
        #expect(cards.first?.displayName == "Alex")
        #expect(cards.first?.profileImageData == cardImage)
    }

    @Test func fallbackNeverReplacesAnAdoptedCloudProfile() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)
        let cloudImage = Data([0x1])
        user.displayName = "Alex"
        user.profileImageData = cloudImage
        try context.save()

        try ReturningUserLinkCoordinator.keepOnboardingDraftAsLocalFallback(
            name: "Ada",
            imageData: pngData(),
            in: context
        )

        #expect(user.displayName == "Alex")
        #expect(user.profileImageData == cloudImage)
    }

    @Test func finishScreenSavesAndPushesWhenTheCloudHasNoProfile() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)

        try ReturningUserLinkCoordinator.applyOnboardingDraftIfCloudHasNone(
            name: "  Ada  ",
            imageData: pngData(),
            in: context
        )

        #expect(user.displayName == "Ada")
        #expect(user.profileImageData?.isEmpty == false)
        let card = try context.fetch(FetchDescriptor<SyncedProfile>()).first
        #expect(card?.displayName == "Ada")
        #expect(card?.profileImageData?.isEmpty == false)
    }

    @Test func finishScreenLetsAUsableCloudProfileWin() throws {
        let context = try makeContext()
        let cloud = SyncedProfile(appleUserID: "apple.1")
        cloud.displayName = "Alex"
        cloud.nameUpdatedAt = Date()
        context.insert(cloud)
        let user = try insertLinkedPlaceholderUser(in: context)

        try ReturningUserLinkCoordinator.applyOnboardingDraftIfCloudHasNone(
            name: "Ada",
            imageData: pngData(),
            in: context
        )

        #expect(user.displayName == "Reader")
        #expect(user.profileImageData == nil)
        #expect(cloud.displayName == "Alex")
    }

    @Test func finishScreenIgnoresAnEmptyDraft() throws {
        let context = try makeContext()
        let user = try insertLinkedPlaceholderUser(in: context)

        try ReturningUserLinkCoordinator.applyOnboardingDraftIfCloudHasNone(
            name: " ",
            imageData: nil,
            in: context
        )

        #expect(user.displayName == "Reader")
        #expect(try context.fetch(FetchDescriptor<SyncedProfile>()).isEmpty)
    }
}
