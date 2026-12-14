import Foundation

/// Folder roles from SPECIAL-USE (RFC 6154) or well-known names.
public enum MailboxRole: String, Codable, Sendable, CaseIterable {
    case inbox, sent, drafts, archive, junk, trash, all, flagged
}

/// One message as fetched from the server: its IMAP identity, flags and parsed content.
public struct IncomingMessage: Sendable, Equatable {
    public var uid: Int64
    public var isSeen: Bool
    public var isFlagged: Bool
    public var size: Int
    public var internalDate: Date?
    public var parsed: ParsedMessage

    public init(uid: Int64, isSeen: Bool, isFlagged: Bool, size: Int, internalDate: Date?, parsed: ParsedMessage) {
        self.uid = uid
        self.isSeen = isSeen
        self.isFlagged = isFlagged
        self.size = size
        self.internalDate = internalDate
        self.parsed = parsed
    }
}

/// What a sync pass learned about one mailbox. Applied atomically.
public struct MailboxBatch: Sendable {
    public var mailboxId: Int64
    public var uidValidity: Int64
    public var uidNext: Int64
    public var messages: [IncomingMessage]
    /// Flags of messages already stored, refreshed from the server.
    public var flagUpdates: [Int64: MessageFlags]
    /// UIDs no longer on the server.
    public var vanishedUIDs: [Int64]

    public init(
        mailboxId: Int64, uidValidity: Int64, uidNext: Int64, messages: [IncomingMessage],
        flagUpdates: [Int64: MessageFlags] = [:], vanishedUIDs: [Int64] = []
    ) {
        self.mailboxId = mailboxId
        self.uidValidity = uidValidity
        self.uidNext = uidNext
        self.messages = messages
        self.flagUpdates = flagUpdates
        self.vanishedUIDs = vanishedUIDs
    }
}

/// A folder as listed by the server.
public struct DiscoveredMailbox: Sendable, Equatable {
    public var path: String
    public var name: String
    public var role: MailboxRole?
    public var isSelectable: Bool

    public init(path: String, name: String, role: MailboxRole?, isSelectable: Bool) {
        self.path = path
        self.name = name
        self.role = role
        self.isSelectable = isSelectable
    }
}

/// What EXAMINE reports about a folder.
public struct MailboxStatus: Sendable, Equatable {
    public var uidValidity: Int64
    public var uidNext: Int64
    public var exists: Int

    public init(uidValidity: Int64, uidNext: Int64, exists: Int) {
        self.uidValidity = uidValidity
        self.uidNext = uidNext
        self.exists = exists
    }
}

public struct MessageFlags: Sendable, Equatable {
    public var seen: Bool
    public var flagged: Bool

    public init(seen: Bool, flagged: Bool) {
        self.seen = seen
        self.flagged = flagged
    }
}
