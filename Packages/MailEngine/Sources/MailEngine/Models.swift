import Foundation

/// Mail domain values shared by the app and, later, the sync engine.
/// Plain `Sendable` values: the local database will be the source of truth.

public enum MailProvider: String, Sendable, Hashable, CaseIterable {
    case iCloud, gmail, fastmail, outlook, proton, imap

    public var displayName: String {
        switch self {
        case .iCloud: "iCloud"
        case .gmail: "Google"
        case .fastmail: "Fastmail"
        case .outlook: "Outlook"
        case .proton: "Proton Mail"
        case .imap: "IMAP"
        }
    }
}

public struct Account: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var address: String
    public var provider: MailProvider
    /// Index into the app's account palette.
    public var paletteIndex: Int
    public var monogram: String

    public init(id: String, name: String, address: String, provider: MailProvider, paletteIndex: Int, monogram: String) {
        self.id = id
        self.name = name
        self.address = address
        self.provider = provider
        self.paletteIndex = paletteIndex
        self.monogram = monogram
    }
}

public struct Contact: Hashable, Sendable, Codable {
    public var name: String
    public var address: String
    /// Organisations get a square avatar with a glyph; people get a round monogram.
    public var brandSymbol: String?

    public init(name: String, address: String, brandSymbol: String? = nil) {
        self.name = name
        self.address = address
        self.brandSymbol = brandSymbol
    }

    public var isBrand: Bool { brandSymbol != nil }

    public var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" }).prefix(2)
        return words.compactMap(\.first).map { String($0) }.joined().uppercased()
    }

    /// Stable across launches (unlike `hashValue`), so a sender keeps its colour.
    public var stableHue: Int {
        address.lowercased().unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }.hashInt
    }
}

private extension UInt32 {
    var hashInt: Int { Int(self % 9973) }
}

public enum Mailbox: String, Sendable, Hashable, CaseIterable {
    case inbox, snoozed, drafts, sent, archive, junk, trash
}

/// Inbox tabs. A message belongs to exactly one.
public enum InboxCategory: String, Sendable, Hashable, CaseIterable {
    case primary, updates, promotions, social
}

/// Cross-cutting smart tags. A message can carry several.
public enum MessageTag: String, Sendable, Hashable, CaseIterable {
    case code, needsReply, receipt, travel, newsletter, security
}

public struct Attachment: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var byteCount: Int
    /// Uniform Type Identifier, e.g. `com.adobe.pdf`.
    public var contentType: String

    public init(name: String, byteCount: Int, contentType: String) {
        self.name = name
        self.byteCount = byteCount
        self.contentType = contentType
    }
}

public enum MessageBody: Hashable, Sendable {
    /// Lightweight Markdown (bold, italic, links, lists).
    case text(String)
    case html(String)

    public var plainText: String {
        switch self {
        case .text(let text): text
        case .html(let html):
            html.replacingOccurrences(of: "(?is)<(head|style|script)\\b.*?</\\1>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

public struct VerificationCode: Hashable, Sendable {
    public var value: String

    public init(value: String) { self.value = value }

    /// `482913` → `482 913`, easier to read and to type.
    public var grouped: String {
        guard value.count == 6 || value.count == 8 else { return value }
        let mid = value.index(value.startIndex, offsetBy: value.count / 2)
        return "\(value[..<mid]) \(value[mid...])"
    }
}

public struct Message: Identifiable, Hashable, Sendable {
    public let id: String
    public var accountID: Account.ID
    public var mailbox: Mailbox
    public var sender: Contact
    public var recipients: [Contact]
    public var subject: String
    public var body: MessageBody
    public var date: Date
    public var isUnread: Bool
    public var isFlagged: Bool
    public var category: InboxCategory
    public var tags: Set<MessageTag>
    public var labels: [String]
    public var attachments: [Attachment]
    public var threadCount: Int
    public var hasUnsubscribe: Bool
    /// BCP 47 language of the body, when known.
    public var language: String

    public init(
        id: String, accountID: Account.ID, mailbox: Mailbox = .inbox, sender: Contact, recipients: [Contact],
        subject: String, body: MessageBody, date: Date, isUnread: Bool = false, isFlagged: Bool = false,
        category: InboxCategory = .primary, tags: Set<MessageTag> = [], labels: [String] = [],
        attachments: [Attachment] = [], threadCount: Int = 1,
        hasUnsubscribe: Bool = false, language: String = "en"
    ) {
        self.id = id
        self.accountID = accountID
        self.mailbox = mailbox
        self.sender = sender
        self.recipients = recipients
        self.subject = subject
        self.body = body
        self.date = date
        self.isUnread = isUnread
        self.isFlagged = isFlagged
        self.category = category
        self.tags = tags
        self.labels = labels
        self.attachments = attachments
        self.threadCount = threadCount
        self.hasUnsubscribe = hasUnsubscribe
        self.language = language
    }

    public var preview: String {
        let text = body.plainText
            .replacingOccurrences(of: "[*_#>`]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return String(text.prefix(160))
    }

    /// The preview without the code: the list already shows it once, in its own chip.
    public var previewWithoutCode: String {
        guard let code = verificationCode else { return preview }
        let sentences = preview.split(separator: ".", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let kept = sentences.filter { !$0.replacingOccurrences(of: " ", with: "").contains(code.value) }
        return kept.isEmpty ? "" : kept.joined(separator: ". ") + "."
    }

    /// Remote resources an HTML body would load. All of them are blocked before loading.
    public var remoteResources: [RemoteResource] {
        guard case .html(let html) = body else { return [] }
        return RemoteContent.resources(in: html)
    }

    // ponytail: detected on every access; fine for demo volumes, store it at ingest when the database lands.
    public var verificationCode: VerificationCode? {
        VerificationCodeDetector.detect(subject: subject, body: body.plainText)
    }

    /// Adds tags that are derived from content rather than from the server.
    public func classified() -> Message {
        var copy = self
        if verificationCode != nil { copy.tags.insert(.code) }
        return copy
    }
}
