import Foundation
import Testing
@testable import Wave

/// B-047: the stub used one process-wide handler, so parallel tests could
/// answer each other's requests.
struct StubURLProtocolTests {
    private let url = URL(string: "https://example.com/same")!

    private func session(answering body: String, holding marker: Marker? = nil) -> URLSession {
        StubURLProtocol.makeSession { request in
            _ = marker
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
            )
            return (response, Data(body.utf8))
        }
    }

    private func body(from session: URLSession) async throws -> String {
        let (data, _) = try await session.data(from: url)
        return String(decoding: data, as: UTF8.self)
    }

    @Test func sessionsRunningAtTheSameTimeKeepTheirOwnAnswers() async throws {
        let first = session(answering: "first")
        defer { first.invalidateAndCancel() }
        let second = session(answering: "second")
        defer { second.invalidateAndCancel() }
        let url = url

        let bodies = try await withThrowingTaskGroup(of: (String, String).self) { group in
            for index in 0..<40 {
                let expected = index.isMultiple(of: 2) ? "first" : "second"
                let session = index.isMultiple(of: 2) ? first : second
                group.addTask {
                    let (data, _) = try await session.data(from: url)
                    return (expected, String(decoding: data, as: UTF8.self))
                }
            }
            var results: [(String, String)] = []
            for try await result in group {
                results.append(result)
            }
            return results
        }

        #expect(bodies.count == 40)
        #expect(bodies.allSatisfy { $0.0 == $0.1 })
    }

    @Test func aNewSessionDoesNotReplaceAnEarlierOne() async throws {
        let first = session(answering: "first")
        defer { first.invalidateAndCancel() }
        let second = session(answering: "second")
        defer { second.invalidateAndCancel() }

        #expect(try await body(from: first) == "first")
    }

    /// The handler, and whatever it captured, must not outlive its session.
    @Test func anInvalidatedSessionReleasesItsHandlerAndLeavesOthersAlone() async throws {
        let other = session(answering: "other")
        defer { other.invalidateAndCancel() }

        weak var released: Marker?
        do {
            let marker = Marker()
            released = marker
            let ending = session(answering: "ending", holding: marker)
            defer { ending.invalidateAndCancel() }
            #expect(try await body(from: ending) == "ending")
            ending.invalidateAndCancel()
        }

        // The session lets go of its delegate shortly after invalidation.
        for _ in 0..<200 where released != nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(released == nil)
        #expect(try await body(from: other) == "other")
    }
}

private final class Marker: Sendable {}
