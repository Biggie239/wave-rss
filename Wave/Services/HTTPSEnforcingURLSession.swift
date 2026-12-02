import Foundation
import os

/// Provides a shared `URLSession` whose redirect handler rewrites any
/// `http://` redirect target to `https://` on the fly. ATS-hardened
/// builds can't follow plain-HTTP redirects, but many feed
/// aggregators (FeedBurner, TechRadar's `/rss` → `/feeds.xml` move,
/// etc.) still emit them. Forcing HTTPS at the redirect layer keeps
/// the user on a secure path and lets the existing
/// `FeedManager.upgradedToHTTPS` migration path persist the upgrade
/// after a successful fetch.
///
/// Usage:
/// ```swift
/// let (data, _) = try await HTTPSEnforcingURLSession.shared.data(from: url)
/// ```
nonisolated enum HTTPSEnforcingURLSession {
    static let shared: URLSession = {
        let config = URLSessionConfiguration.default
        return URLSession(
            configuration: config,
            delegate: RedirectDelegate(),
            delegateQueue: nil
        )
    }()

    private final class RedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let url = request.url else {
                completionHandler(request)
                return
            }
            guard url.scheme?.lowercased() == "http",
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                completionHandler(request)
                return
            }
            components.scheme = "https"
            guard let upgradedURL = components.url else {
                completionHandler(request)
                return
            }
            Logger.feed.info("Rewriting HTTP redirect to HTTPS: \(url.absoluteString, privacy: .public) → \(upgradedURL.absoluteString, privacy: .public)")
            var upgraded = request
            upgraded.url = upgradedURL
            completionHandler(upgraded)
        }
    }
}
