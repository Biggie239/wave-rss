import Foundation
import Testing
@testable import Wave

/// Every Swift package that ships in the app must show its license notice in
/// Settings › Über › Open-Source-Lizenzen (MIT requires it in every copy, B-090).
struct OpenSourceLicensesTests {
    private static let packageResolvedURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Wave.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")

    private struct Resolved: Decodable {
        struct Pin: Decodable { let identity: String }
        let pins: [Pin]
    }

    @Test func everyPinnedPackageHasALicenseNotice() throws {
        let data = try Data(contentsOf: Self.packageResolvedURL)
        let pinned = Set(try JSONDecoder().decode(Resolved.self, from: data).pins.map(\.identity))
        let listed = Set(OpenSourceLicenses.all.map(\.id))

        #expect(!pinned.isEmpty)
        #expect(pinned.subtracting(listed).isEmpty, "Missing license notice for: \(pinned.subtracting(listed).sorted())")
        #expect(listed.subtracting(pinned).isEmpty, "License notice for a package that is no longer used: \(listed.subtracting(pinned).sorted())")
    }

    @Test func everyNoticeKeepsCopyrightAndPermissionText() {
        for license in OpenSourceLicenses.all {
            #expect(license.text.contains("Copyright (c)"), "\(license.name) lost its copyright line")
            #expect(license.text.contains("The above copyright notice and this permission notice shall be included"), "\(license.name) lost its permission notice")
            #expect(license.text.contains("THE SOFTWARE IS PROVIDED \"AS IS\""), "\(license.name) lost its warranty disclaimer")
        }
    }

    @Test func licenseIDsAreUnique() {
        let ids = OpenSourceLicenses.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func sourceCodeLinkPointsToThePublicMirror() {
        #expect(OpenSourceLicenses.sourceCodeURL.absoluteString == "https://github.com/Biggie239/wave-rss")
    }
}
