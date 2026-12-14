import Foundation
import Testing

@testable import MailEngine

@Suite struct MIMEParserTests {
    func parse(_ text: String) -> ParsedMessage { MIMEParser.parse(Data(text.utf8)) }

    @Test func readsHeadersAddressesAndThreadingIds() {
        let message = parse("""
            Message-ID: <ABC@Example.com>\r
            In-Reply-To: <root@example.com>\r
            References: <root@example.com>\r
             <mid@example.com>\r
            Subject: =?UTF-8?B?UsOpdW5pb24=?= =?UTF-8?Q?_demain?=\r
            From: "Doe, Jane" <jane@example.com>\r
            To: team: a@example.com, Bob <b@example.com>;, c@example.com (Cee)\r
            Date: Mon, 7 Dec 2026 09:30:00 +0100 (CET)\r
            List-Unsubscribe: <mailto:u@example.com>\r
            Precedence: bulk\r
            \r
            Body\r
            """)
        #expect(message.messageID == "abc@example.com")
        #expect(message.inReplyTo == "root@example.com")
        #expect(message.references == ["root@example.com", "mid@example.com"])
        #expect(message.subject == "Réunion demain")
        #expect(message.from == Contact(name: "Doe, Jane", address: "jane@example.com"))
        #expect(message.to.map(\.address) == ["a@example.com", "b@example.com", "c@example.com"])
        #expect(message.to.last?.name == "Cee")
        #expect(message.date == Date(timeIntervalSince1970: 1_796_632_200))
        #expect(message.hasListUnsubscribe && message.isBulk)
    }

    @Test func walksMultipartWithEncodingsAndAttachments() {
        let message = parse("""
            Content-Type: multipart/mixed; boundary="outer"\r
            \r
            preamble\r
            --outer\r
            Content-Type: multipart/alternative; boundary=inner\r
            \r
            --inner\r
            Content-Type: text/plain; charset=iso-8859-1\r
            Content-Transfer-Encoding: quoted-printable\r
            \r
            Caf=E9 cr=\r
            =E8me\r
            --inner\r
            Content-Type: text/html; charset=utf-8\r
            Content-Transfer-Encoding: base64\r
            \r
            PHA+Q2Fmw6k8L3A+\r
            --inner--\r
            --outer\r
            Content-Type: application/pdf; name="r.pdf"\r
            Content-Disposition: attachment; filename*=UTF-8''re%C3%A7u.pdf\r
            Content-Transfer-Encoding: base64\r
            \r
            JVBERi0xLjQ=\r
            --outer\r
            Content-Type: image/png\r
            Content-ID: <logo@x>\r
            Content-Transfer-Encoding: base64\r
            \r
            iVBORw==\r
            --outer--\r
            """)
        #expect(message.textBody == "Café crème")
        #expect(message.htmlBody == "<p>Café</p>")
        #expect(message.attachments.count == 2)
        #expect(message.attachments[0] == ParsedAttachment(filename: "reçu.pdf", contentType: "application/pdf", byteCount: 8, contentID: nil, isInline: false))
        #expect(message.attachments[1].isInline && message.attachments[1].contentID == "logo@x")
    }

    @Test func survivesMalformedInput() {
        #expect(parse("").subject == "")
        #expect(parse("garbage without headers").textBody != nil)
        let broken = parse("Content-Type: multipart/mixed; boundary=b\r\n\r\n--b\r\nContent-Type: text/plain\r\n\r\nno closing boundary")
        #expect(broken.textBody == "no closing boundary")
        #expect(parse("From: not an address\r\n\r\n").from == nil)
    }

    @Test func linksOutsideTheWebAreBlocked() {
        #expect(LinkPolicy.decide(URL(string: "https://example.com")!) == .openInBrowser(URL(string: "https://example.com")!))
        #expect(LinkPolicy.decide(URL(string: "mailto:a%40b.com?subject=x")!) == .compose(to: "a@b.com"))
        for blocked in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "x-apple-helpviewer://x"] {
            #expect(LinkPolicy.decide(URL(string: blocked)!) == .block)
        }
    }

    @Test func verificationCodesExpire() {
        let received = Date(timeIntervalSince1970: 0)
        #expect(VerificationCodeDetector.expiry(subject: "Code", body: "It expires in 10 minutes.", receivedAt: received) == received.addingTimeInterval(600))
        #expect(VerificationCodeDetector.expiry(subject: "Code", body: "Ce code est valable 2 heures", receivedAt: received) == received.addingTimeInterval(7200))
        #expect(VerificationCodeDetector.expiry(subject: "Code", body: "Use it soon", receivedAt: received) == received.addingTimeInterval(900))
    }
}
