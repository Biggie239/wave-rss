import Testing
import Foundation
@testable import Wave

@MainActor
struct IPadColumnLayoutModeTests {

    @Test func resolvedDefaultsToThreeColumn() {
        #expect(IPadColumnLayoutMode.resolved(from: nil) == .threeColumn)
        #expect(IPadColumnLayoutMode.resolved(from: "") == .threeColumn)
        #expect(IPadColumnLayoutMode.resolved(from: "unknown") == .threeColumn)
        #expect(IPadColumnLayoutMode.resolved(from: "threeColumn") == .threeColumn)
        #expect(IPadColumnLayoutMode.resolved(from: "twoColumn") == .twoColumn)
    }

    @Test func threeColumnUsesSelectionRouting() {
        #expect(IPadArticleRouting.usesColumnSelection(.threeColumn) == true)
        #expect(IPadArticleRouting.usesColumnSelection(.twoColumn) == false)
    }
}
