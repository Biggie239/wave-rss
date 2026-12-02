import SwiftUI

// MARK: - Error & Loading Components

enum FeedError: LocalizedError {
    case noConnection
    case timeout
    case notFound
    case serverError
    case sslError
    case invalidFeed
    case autodiscoveryFailed(originalURL: URL)
    case unknown(Error)

    var errorDescription: String? {
        switch self {
        case .noConnection: return String(localized: "Du bist offline")
        case .timeout: return String(localized: "Anfrage abgelaufen")
        case .notFound: return String(localized: "Feed nicht gefunden")
        case .serverError: return String(localized: "Server-Fehler")
        case .sslError: return String(localized: "Verbindung nicht sicher")
        case .invalidFeed: return String(localized: "Ungültiger Feed")
        case .autodiscoveryFailed: return String(localized: "Kein RSS-Feed gefunden")
        case .unknown: return String(localized: "Feed konnte nicht geladen werden")
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .noConnection: return String(localized: "Überprüfe deine Internetverbindung und versuche es erneut.")
        case .timeout: return String(localized: "Der Feed hat zu lange gebraucht. Versuche es später erneut.")
        case .notFound: return String(localized: "Diese Feed-URL existiert nicht. Überprüfe die URL und versuche es erneut.")
        case .serverError: return String(localized: "Der Server hat Probleme. Versuche es später erneut.")
        case .sslError: return String(localized: "Die Verbindung ist nicht sicher. Der Feed ist möglicherweise nicht verfügbar.")
        case .invalidFeed: return String(localized: "Diese URL enthält keinen gültigen RSS- oder Atom-Feed.")
        case .autodiscoveryFailed: return String(localized: "Diese Website hat keinen RSS-Feed oder der Feed wurde eingestellt.")
        case .unknown(let underlying):
            // Surface the actual underlying message so the user (and we)
            // see *what* failed rather than a generic "etwas ist
            // schiefgelaufen". Falls back to a generic line if the
            // system-provided message is empty.
            let message = (underlying as NSError).localizedDescription
            if !message.isEmpty {
                return message
            }
            return String(localized: "Ein unerwarteter Fehler ist aufgetreten. Bitte versuche es erneut.")
        }
    }

    var icon: String {
        switch self {
        case .noConnection: return "wifi.slash"
        case .timeout: return "clock.badge.exclamationmark"
        case .notFound: return "magnifyingglass"
        case .serverError: return "exclamationmark.icloud"
        case .sslError: return "lock.slash"
        case .invalidFeed: return "doc.text.magnifyingglass"
        case .autodiscoveryFailed: return "link.badge.plus"
        case .unknown: return "exclamationmark.triangle"
        }
    }

    static func classify(_ error: Error) -> FeedError {
        // Wave-internal parser errors get explicit classification first
        // so the user sees "Ungültiger Feed" instead of the generic
        // "Etwas ist schiefgelaufen" whenever XML parsing fails.
        if let rssError = error as? RSSError {
            switch rssError {
            case .invalidURL:
                return .notFound
            case .parsingFailed:
                return .invalidFeed
            }
        }

        let nsError = error as NSError
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return .noConnection
        case NSURLErrorTimedOut:
            return .timeout
        case NSURLErrorCannotFindHost, NSURLErrorFileDoesNotExist:
            return .notFound
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
            return .sslError
        default:
            if nsError.domain == NSURLErrorDomain && (500...599).contains(nsError.code) {
                return .serverError
            }
            return .unknown(error)
        }
    }
}

// MARK: - Extraction Error Handling

nonisolated enum ExtractionError: String, Codable, Equatable, Sendable {
    case paywall
    case javascriptRequired
    case insufficientContent
    case networkFailure
    case none

    var errorDescription: String? {
        switch self {
        case .paywall: return String(localized: "Paywall erkannt")
        case .javascriptRequired: return String(localized: "JavaScript erforderlich")
        case .insufficientContent: return String(localized: "Inhalt zu kurz")
        case .networkFailure: return String(localized: "Netzwerkfehler")
        case .none: return nil
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .paywall:
            return String(localized: "Dieser Artikel erfordert ein Abo.")
        case .javascriptRequired:
            return String(localized: "Diese Website lädt Inhalte mit JavaScript. Versuche sie im Browser zu öffnen.")
        case .insufficientContent:
            return String(localized: "Es konnte nicht genug Inhalt von dieser Seite extrahiert werden.")
        case .networkFailure:
            return String(localized: "Artikel konnte nicht heruntergeladen werden. Überprüfe deine Verbindung.")
        case .none:
            return nil
        }
    }

    var icon: String {
        switch self {
        case .paywall: return "lock.doc"
        case .javascriptRequired: return "chevron.left.forwardslash.chevron.right"
        case .insufficientContent: return "doc.text.magnifyingglass"
        case .networkFailure: return "wifi.slash"
        case .none: return ""
        }
    }
}

/// Inline two-line error banner for refresh failures in
/// `ArticleListView`. Shows the user-friendly
/// `errorDescription` (headline) plus `recoverySuggestion` (caption)
/// and a localised "Erneut versuchen" CTA — replaces the previous
/// one-line generic banner that said "Etwas ist schiefgelaufen / Retry".
struct RefreshErrorBanner: View {
    let error: FeedError
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: error.icon)
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 2) {
                Text(error.errorDescription ?? String(localized: "Fehler"))
                    .font(.subheadline.weight(.semibold))
                if let suggestion = error.recoverySuggestion {
                    Text(suggestion)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Button(String(localized: "Erneut versuchen"), action: onRetry)
                .font(.footnote.weight(.medium))
        }
        .foregroundStyle(.white)
        .errorBanner(type: .error)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(
            "\(error.errorDescription ?? "") \(error.recoverySuggestion ?? "")"
        ))
    }
}

// MARK: - Extraction Error View (Enhanced UI)

/// Enhanced error view for article extraction failures
/// Provides clear messaging and primary action based on error type
struct ExtractionErrorView: View {
    let error: ExtractionError
    var onRetry: (() -> Void)?
    var onOpenBrowser: (() -> Void)?

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            // Icon with colored background
            ZStack {
                Circle()
                    .fill(iconBackgroundColor.opacity(0.15))
                    .frame(width: 80, height: 80)

                Image(systemName: error.icon)
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(iconBackgroundColor)
            }

            // Title
            Text(error.errorDescription ?? "Extraktion fehlgeschlagen")
                .font(.title3.weight(.semibold))

            // Description
            Text(errorDescription)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            // Actions
            VStack(spacing: DesignTokens.Spacing.sm) {
                // Primary action: Open in Browser (for JS/Paywall errors)
                if shouldShowBrowserAsPrimary {
                    GlassButton(String(localized: "In Safari öffnen"), icon: "safari", style: .primary) {
                        onOpenBrowser?()
                    }

                    if let onRetry {
                        Button {
                            onRetry()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.footnote)
                                Text("Erneut versuchen")
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.secondary)
                        }
                        .padding(.top, DesignTokens.Spacing.xs)
                    }
                } else {
                    // Primary action: Retry (for other errors)
                    if let onRetry {
                        GlassButton(String(localized: "Erneut versuchen"), icon: "arrow.clockwise", style: .primary) {
                            onRetry()
                        }
                    }

                    Button {
                        onOpenBrowser?()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                                .font(.footnote)
                            Text("Im Browser öffnen")
                                .font(.subheadline)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, DesignTokens.Spacing.xs)
                }
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(maxWidth: .infinity)
        .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg))
    }

    private var shouldShowBrowserAsPrimary: Bool {
        switch error {
        case .javascriptRequired, .paywall:
            return true
        default:
            return false
        }
    }

    private var iconBackgroundColor: Color {
        switch error {
        case .javascriptRequired:
            return .orange
        case .paywall:
            return .purple
        case .insufficientContent:
            return .yellow
        case .networkFailure:
            return .red
        case .none:
            return .gray
        }
    }

    private var errorDescription: String {
        switch error {
        case .javascriptRequired:
            return String(localized: "Diese Website verwendet JavaScript um Inhalte anzuzeigen. Der Artikel kann nicht in der App angezeigt werden, aber du kannst ihn in Safari lesen.")
        case .paywall:
            return String(localized: "Dieser Artikel scheint hinter einer Paywall zu sein. Öffne ihn im Browser, um dich mit deinem Abo anzumelden.")
        case .insufficientContent:
            return String(localized: "Wir konnten nicht genug Inhalt von dieser Seite extrahieren. Der Artikel verwendet möglicherweise ein ungewöhnliches Format.")
        case .networkFailure:
            return String(localized: "Der Artikel konnte nicht heruntergeladen werden. Überprüfe deine Internetverbindung und versuche es erneut.")
        case .none:
            return ""
        }
    }
}
