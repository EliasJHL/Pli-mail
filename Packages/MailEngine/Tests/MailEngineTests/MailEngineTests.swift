import Foundation
import Testing

@testable import MailEngine

@Suite struct VerificationCodeDetectorTests {
    @Test(arguments: [
        ("Your Harbor sign-in code", "Use 482913 to sign in to Harbor. It expires in 10 minutes.", "482913"),
        ("Verify your email", "Enter 731 052 to verify your address.", "731052"),
        ("Cardinal ID", "Your verification code is K7QM2X. Do not share it.", "K7QM2X"),
        ("Votre code de connexion", "Saisissez 5820 pour vous connecter.", "5820"),
        ("Login attempt", "Code: 90-41-77? No: your one-time passcode is 184 220.", "184220"),
    ])
    func findsCodes(subject: String, body: String, expected: String) {
        #expect(VerificationCodeDetector.detect(subject: subject, body: body)?.value == expected)
    }

    @Test(arguments: [
        ("Your order shipped", "Order 48213 is on its way. Tracking 1Z999AA10123456784."),
        ("Receipt", "You paid $42.80 at Juniper Café with the card ending 4242."),
        ("Winter sale", "Use promo code SAVE20 for 20% off until 12/31."),
        ("Call us", "Questions about your login? Call +1 415 555 0134."),
        ("Shipping update", "Your shipping label 2026 is ready."),
        ("Annual report", "Revenue grew in 2026 and the team doubled."),
    ])
    func ignoresLookalikes(subject: String, body: String) {
        #expect(VerificationCodeDetector.detect(subject: subject, body: body) == nil)
    }

    @Test func groupsSixDigitsForReading() {
        #expect(VerificationCode(value: "482913").grouped == "482 913")
        #expect(VerificationCode(value: "K7QM2X").grouped == "K7Q M2X")
        #expect(VerificationCode(value: "5820").grouped == "5820")
    }
}

@Suite struct SearchQueryTests {
    let now = Date(timeIntervalSince1970: 1_797_000_000)

    func message(
        _ subject: String, from name: String, body: String = "", unread: Bool = false, attachments: Int = 0,
        hoursAgo: Double = 1
    ) -> Message {
        Message(
            id: UUID().uuidString, accountID: "a", sender: Contact(name: name, address: "\(name.lowercased())@example.com"),
            recipients: [], subject: subject, body: .text(body), date: now.addingTimeInterval(-hoursAgo * 3600),
            isUnread: unread,
            attachments: (0..<attachments).map { Attachment(name: "f\($0).pdf", byteCount: 1, contentType: "com.adobe.pdf") }
        )
    }

    @Test func parsesFillerAndFilters() {
        let query = SearchQuery("show unread mails with attachments from maya today")
        #expect(query.unreadOnly && query.withAttachments)
        #expect(query.sender == "maya")
        #expect(query.dateRange == .today)
        #expect(query.terms.isEmpty)
    }

    @Test func toleratesTyposAndPlurals() {
        let delivered = message("Your order was delivered", from: "Parcel")
        #expect(SearchQuery("parcel ordr delivred").matches(delivered, now: now))
        #expect(SearchQuery("orders").matches(delivered, now: now))
        #expect(!SearchQuery("invoice").matches(delivered, now: now))
    }

    @Test func findsCodesBySender() {
        let code = message("Your sign-in code", from: "Harbor", body: "Use 482913 to sign in.")
        let other = message("Weekly digest", from: "Harbor", body: "Nothing new.")
        #expect(SearchQuery("otp from harbor").matches(code, now: now))
        #expect(!SearchQuery("otp from harbor").matches(other, now: now))
    }

    @Test func appliesStateFilters() {
        let unread = message("Plan", from: "Maya", unread: true, attachments: 2)
        let read = message("Plan", from: "Maya", attachments: 0, hoursAgo: 30)
        let query = SearchQuery("unread with attachments today")
        #expect(query.matches(unread, now: now))
        #expect(!query.matches(read, now: now))
    }
}

@Suite struct PreviewTests {
    @Test func codeIsNotRepeatedInPreview() {
        let message = Message(
            id: "c", accountID: "a", sender: Contact(name: "Harbor", address: "h@example.com"), recipients: [],
            subject: "Your Harbor sign-in code",
            body: .text("Use **482913** to sign in to Harbor. This code expires in 10 minutes."), date: .now)
        #expect(message.previewWithoutCode == "This code expires in 10 minutes.")
        #expect(!message.previewWithoutCode.contains("482913"))
    }

    @Test func previewIsUntouchedWithoutCode() {
        let message = Message(
            id: "p", accountID: "a", sender: Contact(name: "Maya", address: "m@example.com"), recipients: [],
            subject: "Plan", body: .text("Hi Alex. The plan is attached."), date: .now)
        #expect(message.previewWithoutCode == message.preview)
    }
}

@Suite struct RemoteContentTests {
    @Test func listsEveryRemoteLoadAndFlagsLikelyTrackers() {
        let html = """
            <img src="https://cdn.example.com/hero.jpg" alt="">
            <img class="px" src="https://open.news.example/p.gif">
            <img src='https://t.mailmetrics.example/o/82' width="1" height="1">
            <div style="background: url('https://cdn.example.com/bg.png')"></div>
            <img src="cid:logo@local"> <a href="https://news.example/unsubscribe">Unsubscribe</a>
            """
        let found = RemoteContent.resources(in: html)
        #expect(found.count == 4)  // links are navigation, not loads; cid: is local
        #expect(found.filter(\.isLikelyTracker).count == 2)
    }

    @Test func plainTextHasNoRemoteContent() {
        let message = Message(
            id: "t", accountID: "a", sender: Contact(name: "A", address: "a@example.com"), recipients: [],
            subject: "Hi", body: .text("Visit https://example.com"), date: .now)
        #expect(message.remoteResources.isEmpty)
    }
}

@Suite struct WordDiffTests {
    @Test func highlightsOnlyChangedWords() {
        let original = "I think the timline works for thursday"
        let revised = "I think the timeline works for Thursday"
        let changed = WordDiff.changedRanges(from: original, to: revised).map { String(revised[$0]) }
        #expect(changed == ["timeline"])  // case-only changes are not highlighted
    }

    @Test func emptyRevisionHasNoChanges() {
        #expect(WordDiff.changedRanges(from: "Hello there", to: "").isEmpty)
    }
}
