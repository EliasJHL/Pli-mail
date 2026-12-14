import Foundation
import GRDB
import MailEngine

/// A mail account. Credentials are never stored here: they live in the Keychain, keyed by `id`.
public struct StoredAccount: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "account"

    public var id: String
    public var name: String
    public var address: String
    public var provider: String
    public var paletteIndex: Int
    public var monogram: String
    public var imapHost: String
    public var imapPort: Int
    public var username: String
    /// `password` or `oauth2`.
    public var authMethod: String
    public var createdAt: Date

    public init(
        id: String, name: String, address: String, provider: String, paletteIndex: Int, monogram: String,
        imapHost: String, imapPort: Int, username: String, authMethod: String, createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.provider = provider
        self.paletteIndex = paletteIndex
        self.monogram = monogram
        self.imapHost = imapHost
        self.imapPort = imapPort
        self.username = username
        self.authMethod = authMethod
        self.createdAt = createdAt
    }
}

public struct StoredMailbox: Codable, Sendable, Hashable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "mailbox"

    public var id: Int64?
    public var accountId: String
    /// Server path, e.g. `INBOX` or `[Gmail]/Sent Mail`.
    public var path: String
    public var name: String
    public var role: MailboxRole?
    public var isSelectable: Bool

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// Where synchronization of one mailbox stands. Advanced only in the same transaction as the
/// messages it describes, so an interrupted sync resumes from a consistent point.
public struct SyncState: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "syncState"

    public var mailboxId: Int64
    public var uidValidity: Int64
    public var uidNext: Int64
    /// Highest UID stored locally.
    public var highestUID: Int64
    public var lastSyncedAt: Date?
}

public struct StoredConversation: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "conversation"

    public var id: String
    public var accountId: String
    public var subject: String
    public var latestDate: Date
    public var messageCount: Int
}

public struct StoredMessage: Codable, Sendable, Hashable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "message"

    public var id: Int64?
    public var accountId: String
    public var mailboxId: Int64
    public var uid: Int64
    public var messageIdHeader: String?
    public var conversationId: String
    public var subject: String
    public var senderName: String
    public var senderAddress: String
    public var recipients: [Contact]
    public var date: Date
    public var isSeen: Bool
    public var isFlagged: Bool
    public var size: Int
    public var preview: String
    public var hasAttachments: Bool
    public var bodyText: String?
    public var bodyHTML: String?
    public var hasListUnsubscribe: Bool
    public var isBulk: Bool

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct StoredAttachment: Codable, Sendable, Hashable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "attachment"

    public var id: Int64?
    public var messageId: Int64
    public var filename: String
    public var contentType: String
    public var byteCount: Int
    public var contentId: String?
    public var isInline: Bool

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct StoredLabel: Codable, Sendable, Hashable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "label"

    public var id: Int64?
    public var accountId: String
    public var name: String
    public var colorIndex: Int

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct StoredDraft: Codable, Sendable, Hashable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "draft"

    public var id: Int64?
    public var accountId: String
    public var subject: String
    public var to: [Contact]
    public var body: String
    public var replyToMessageId: Int64?
    public var updatedAt: Date

    public init(accountId: String, subject: String, to: [Contact], body: String, replyToMessageId: Int64? = nil, updatedAt: Date = .now) {
        self.accountId = accountId
        self.subject = subject
        self.to = to
        self.body = body
        self.replyToMessageId = replyToMessageId
        self.updatedAt = updatedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// What the interface shows: accounts and their newest messages.
public struct LibrarySnapshot: Sendable {
    public var accounts: [StoredAccount]
    public var messages: [Message]
}
