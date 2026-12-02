import Foundation

/// Shared `URLProtocol` stub for WaveTests.
///
/// Every session made by `makeSession(handler:)` answers with its own
/// handler, so suites that run in parallel cannot receive each other's
/// responses or clear each other's handler (B-047). The session tags each
/// task it creates; the protocol looks the handler up by that tag.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {

    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private static var handlers: [String: Handler] = [:]

    /// Ephemeral session that answers every request with `handler`.
    ///
    /// A `URLSession` keeps its delegate until it is invalidated, and the
    /// handler stays registered that long. Callers end the session in the
    /// test: `defer { session.invalidateAndCancel() }`.
    static func makeSession(handler: @escaping Handler) -> URLSession {
        let token = UUID().uuidString
        register(handler, for: token)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config, delegate: TaskTagger(token: token), delegateQueue: nil)
    }

    private static func register(_ handler: Handler?, for token: String) {
        lock.lock()
        defer { lock.unlock() }
        handlers[token] = handler
    }

    private static func handler(for token: String?) -> Handler? {
        guard let token else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return handlers[token]
    }

    /// Marks each task with its session's token before the task starts, and
    /// drops the handler once the session lets go of its delegate.
    private final class TaskTagger: NSObject, URLSessionTaskDelegate {
        private let token: String

        init(token: String) {
            self.token = token
        }

        deinit {
            StubURLProtocol.register(nil, for: token)
        }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            task.taskDescription = token
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canInit(with task: URLSessionTask) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler(for: task?.taskDescription) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
