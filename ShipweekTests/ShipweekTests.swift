import Foundation
import Testing
@testable import Shipweek

struct ReplyRuleTests {
    @Test func needsTwentyCharacters() {
        #expect(!Rules.isValidReply("too short"))
        #expect(Rules.isValidReply("This is exactly 20!!"))
    }

    @Test func ignoresSurroundingWhitespace() {
        #expect(!Rules.isValidReply("   short reply      \n\n     "))
        #expect(Rules.charactersStillNeeded("  12345  ") == 15)
        #expect(Rules.charactersStillNeeded(String(repeating: "a", count: 25)) == 0)
    }
}

struct LinkRuleTests {
    @Test(arguments: [
        "",
        "https://testflight.apple.com/join/AbC123",
        "https://apps.apple.com/app/id123456",
        "https://play.google.com/store/apps/details?id=com.example",
    ])
    func acceptsAllowedLinks(_ link: String) {
        #expect(Rules.isValidLink(link))
    }

    @Test(arguments: [
        "http://testflight.apple.com/join/abc",
        "https://example.com/app",
        "https://testflight.apple.com.evil.com/join",
        "testflight.apple.com/join/abc",
        "https://play.google.com",
    ])
    func rejectsOtherLinks(_ link: String) {
        #expect(!Rules.isValidLink(link))
    }
}

struct UpdateRuleTests {
    @Test func needsShippedAndAsk() {
        #expect(!Rules.isValidUpdate(shipped: "", ask: "Is it fast?", link: ""))
        #expect(!Rules.isValidUpdate(shipped: "Shipped login", ask: "  ", link: ""))
        #expect(Rules.isValidUpdate(shipped: "Shipped login", ask: "Is it fast?", link: ""))
        #expect(!Rules.isValidUpdate(shipped: "Shipped login", ask: "Is it fast?", link: "https://example.com/x"))
    }
}

struct WeekTests {
    private func date(_ iso: String) -> Date {
        try! Date(iso, strategy: .iso8601)
    }

    @Test func weekStartsMondayUTC() {
        #expect(Rules.weekStart(for: date("2026-11-29T23:59:00Z")) == "2026-11-23") // Sunday
        #expect(Rules.weekStart(for: date("2026-11-30T00:00:00Z")) == "2026-11-30") // Monday
        #expect(Rules.weekStart(for: date("2026-12-02T12:00:00Z")) == "2026-11-30")
    }
}

@Suite struct PushRoutingTests {
    @Test func eachKindOpensItsTab() {
        #expect(Push.tab(for: "review") == .review)
        #expect(Push.tab(for: "reply") == .project)
        #expect(Push.tab(for: "reminder") == .thisWeek)
        #expect(Push.tab(for: "something-else") == nil)
        #expect(Push.tab(for: nil) == nil)
    }
}
