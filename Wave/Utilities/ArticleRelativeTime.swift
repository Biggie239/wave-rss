import Foundation

/// Static relative time for article cards (doesn't auto-update like
/// `Text(date, style: .relative)`). Wording comes from the system so it
/// follows the app language instead of a hardcoded English suffix.
enum ArticleRelativeTime {
    /// Cached per language. Allocating a formatter per row was a measurable
    /// hotspot during fast scroll.
    private static var formatters: [String: RelativeDateTimeFormatter] = [:]

    static func string(from date: Date, now: Date = Date(), locale: Locale = .current) -> String {
        let interval = now.timeIntervalSince(date)

        if interval < 60 {
            return Date.RelativeFormatStyle(presentation: .named, locale: locale).format(Date())
        } else if interval < 3600 {
            return formatter(for: locale).localizedString(from: DateComponents(minute: -Int(interval / 60)))
        } else if interval < 86400 {
            return formatter(for: locale).localizedString(from: DateComponents(hour: -Int(interval / 3600)))
        } else if interval < 604800 {
            return formatter(for: locale).localizedString(from: DateComponents(day: -Int(interval / 86400)))
        } else {
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
        }
    }

    private static func formatter(for locale: Locale) -> RelativeDateTimeFormatter {
        if let cached = formatters[locale.identifier] { return cached }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = wordingLocale(for: locale)
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .numeric
        formatters[locale.identifier] = formatter
        return formatter
    }

    /// US English abbreviates with a period ("18 min. ago"), which clashes
    /// with the reading time next to it ("4 min"). British English writes the
    /// same words without one, so every English region uses that form.
    private static func wordingLocale(for locale: Locale) -> Locale {
        locale.language.languageCode == .english ? Locale(identifier: "en_GB") : locale
    }
}
