import Testing
import Foundation
@testable import Wave

@MainActor
struct PaywallStatusStorageTests {

    // MARK: - storageKind

    @Test func storageKindMatchesEachCaseName() {
        #expect(PaywallStatus.free.storageKind == "free")
        #expect(PaywallStatus.soft(reason: .domainAllowlistMetered).storageKind == "soft")
        #expect(PaywallStatus.hard(reason: .piano).storageKind == "hard")
    }

    // MARK: - from(kind:reasonRaw:) round-trip

    @Test func roundTripSoftDomainAllowlistMetered() {
        let original = PaywallStatus.soft(reason: .domainAllowlistMetered)
        let restored = PaywallStatus.from(
            kind: original.storageKind,
            reasonRaw: original.reason?.rawValue
        )
        #expect(restored == original)
    }

    @Test func roundTripHardJSONLD() {
        let original = PaywallStatus.hard(reason: .jsonLDIsAccessibleForFree)
        let restored = PaywallStatus.from(
            kind: original.storageKind,
            reasonRaw: original.reason?.rawValue
        )
        #expect(restored == original)
    }

    @Test func roundTripFree() {
        let original = PaywallStatus.free
        let restored = PaywallStatus.from(
            kind: original.storageKind,
            reasonRaw: original.reason?.rawValue
        )
        #expect(restored == original)
    }

    // MARK: - Defaults & legacy

    @Test func nilKindRestoresAsFree() {
        #expect(PaywallStatus.from(kind: nil, reasonRaw: nil) == .free)
    }

    @Test func unknownKindFallsBackToFree() {
        #expect(PaywallStatus.from(kind: "klingon", reasonRaw: "piano") == .free)
    }

    @Test func kindIsCaseInsensitive() {
        #expect(PaywallStatus.from(kind: "SOFT", reasonRaw: "piano") == .soft(reason: .piano))
    }

    @Test func softKindWithMissingReasonFallsBackToMetered() {
        // Better to surface a banner with a generic reason than to
        // silently treat a known-soft article as free.
        #expect(PaywallStatus.from(kind: "soft", reasonRaw: nil) == .soft(reason: .domainAllowlistMetered))
    }

    @Test func hardKindWithUnparseableReasonFallsBackToGeneric() {
        #expect(PaywallStatus.from(kind: "hard", reasonRaw: "definitelyNotARealReason") == .hard(reason: .genericPaywallSelector))
    }
}
