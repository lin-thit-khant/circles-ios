import Foundation

/// Client-side copies of the database rules, so forms can explain a problem
/// before the server rejects it. The database stays the source of truth.
enum Rules {
    static let replyMinimum = 20
    static let reviewsPerUpdate = 2

    static func isValidReply(_ body: String) -> Bool {
        body.trimmingCharacters(in: .whitespacesAndNewlines).count >= replyMinimum
    }

    static func charactersStillNeeded(_ body: String) -> Int {
        max(0, replyMinimum - body.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    private static let linkHosts = ["testflight.apple.com", "apps.apple.com", "play.google.com"]

    /// Empty is fine (the link is optional). Otherwise it must be an https
    /// TestFlight, App Store or Google Play link.
    static func isValidLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard trimmed.count <= 500,
              let url = URL(string: trimmed),
              url.scheme == "https",
              let host = url.host(),
              linkHosts.contains(host),
              trimmed.hasPrefix("https://\(host)/")
        else { return false }
        return true
    }

    static func isValidUpdate(shipped: String, ask: String, link: String) -> Bool {
        !shipped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && isValidLink(link)
    }

    /// Monday of the current week in UTC, as the database computes it.
    static func weekStart(for date: Date = .now) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let monday = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: monday)
    }
}
