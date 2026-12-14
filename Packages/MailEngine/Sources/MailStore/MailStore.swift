import Foundation
import GRDB
import MailEngine

/// The local mail database: the single source of truth the interface reads from.
/// Every write is a transaction; sync batches are idempotent, so a repeated or interrupted
/// pass never leaves duplicates or half-written state.
public final class MailStore: Sendable {
    public let writer: any DatabaseWriter

    public init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Schema.migrator.migrate(writer)
    }

    /// Volatile store, for tests and for the demo mailbox (which must never touch real data).
    public static func inMemory() throws -> MailStore {
        try MailStore(writer: DatabaseQueue())
    }

    /// On-disk store in WAL mode: readers never block the sync writer.
    public static func onDisk(at url: URL) throws -> MailStore {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.label = "Pli.MailStore"
        return try MailStore(writer: DatabasePool(path: url.path, configuration: configuration))
    }

    // MARK: Accounts

    public func save(_ account: StoredAccount) throws {
        try writer.write { try account.save($0) }
    }

    public func accounts() throws -> [StoredAccount] {
        try writer.read { try StoredAccount.order(Column("createdAt")).fetchAll($0) }
    }

    /// Removes the account and, by cascade, everything stored for it. Nothing on the server changes.
    public func deleteAccount(_ id: String) throws {
        _ = try writer.write { try StoredAccount.deleteOne($0, key: id) }
    }

    // MARK: Mailboxes

    /// Records the folders the server listed; folders that disappeared are removed with their mail.
    @discardableResult
    public func syncMailboxes(accountId: String, _ discovered: [DiscoveredMailbox]) throws -> [StoredMailbox] {
        try writer.write { db in
            let existing = try StoredMailbox.filter(Column("accountId") == accountId).fetchAll(db)
            var byPath = Dictionary(uniqueKeysWithValues: existing.map { ($0.path, $0) })
            for found in discovered {
                var mailbox = byPath[found.path]
                    ?? StoredMailbox(id: nil, accountId: accountId, path: found.path, name: found.name, role: found.role, isSelectable: found.isSelectable)
                mailbox.name = found.name
                mailbox.role = found.role
                mailbox.isSelectable = found.isSelectable
                try mailbox.save(db)
                byPath[found.path] = mailbox
            }
            let kept = Set(discovered.map(\.path))
            for gone in existing where !kept.contains(gone.path) { try gone.delete(db) }
            return try StoredMailbox.filter(Column("accountId") == accountId).order(Column("path")).fetchAll(db)
        }
    }

    public func mailboxes(accountId: String) throws -> [StoredMailbox] {
        try writer.read { try StoredMailbox.filter(Column("accountId") == accountId).order(Column("path")).fetchAll($0) }
    }

    public func syncState(mailboxId: Int64) throws -> SyncState? {
        try writer.read { try SyncState.fetchOne($0, key: mailboxId) }
    }

    /// The server changed UIDVALIDITY: every stored UID for this folder is meaningless now.
    public func resetMailbox(_ mailboxId: Int64) throws {
        try writer.write { db in
            try StoredMessage.filter(Column("mailboxId") == mailboxId).deleteAll(db)
            _ = try SyncState.deleteOne(db, key: mailboxId)
            try Self.refreshConversations(db, ids: nil)
        }
    }

    // MARK: Sync batches

    /// Stores what one sync pass fetched, together with the new sync state, in one transaction.
    /// A message already stored (same folder, same UID) only has its flags refreshed.
    public func apply(_ batch: MailboxBatch) throws {
        try writer.write { db in
            guard let mailbox = try StoredMailbox.fetchOne(db, key: batch.mailboxId) else { return }
            var touched = Set<String>()

            for incoming in batch.messages {
                if var existing = try StoredMessage
                    .filter(Column("mailboxId") == batch.mailboxId && Column("uid") == incoming.uid).fetchOne(db)
                {
                    existing.isSeen = incoming.isSeen
                    existing.isFlagged = incoming.isFlagged
                    try existing.update(db)
                    continue
                }
                let parsed = incoming.parsed
                let conversationId = try Self.conversationId(for: parsed, accountId: mailbox.accountId, db: db)
                var stored = StoredMessage(
                    id: nil, accountId: mailbox.accountId, mailboxId: batch.mailboxId, uid: incoming.uid,
                    messageIdHeader: parsed.messageID, conversationId: conversationId,
                    subject: parsed.subject, senderName: parsed.from?.name ?? "", senderAddress: parsed.from?.address ?? "",
                    recipients: parsed.to + parsed.cc, date: parsed.date ?? incoming.internalDate ?? .now,
                    isSeen: incoming.isSeen, isFlagged: incoming.isFlagged, size: incoming.size,
                    preview: String(parsed.plainText.collapsingSpaces.prefix(200)),
                    hasAttachments: parsed.attachments.contains { !$0.isInline },
                    // Plain text always, even for HTML-only mail: search and previews read it.
                    bodyText: parsed.plainText, bodyHTML: parsed.htmlBody,
                    hasListUnsubscribe: parsed.hasListUnsubscribe, isBulk: parsed.isBulk)
                try stored.insert(db)
                guard let messageId = stored.id else { continue }
                for reference in Set(parsed.references + [parsed.inReplyTo].compactMap { $0 }) {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO messageReference (messageId, referencedId) VALUES (?, ?)",
                        arguments: [messageId, reference])
                }
                for attachment in parsed.attachments {
                    var record = StoredAttachment(
                        id: nil, messageId: messageId, filename: attachment.filename, contentType: attachment.contentType,
                        byteCount: attachment.byteCount, contentId: attachment.contentID, isInline: attachment.isInline)
                    try record.insert(db)
                }
                touched.insert(conversationId)
            }

            for (uid, flags) in batch.flagUpdates {
                try db.execute(
                    sql: "UPDATE message SET isSeen = ?, isFlagged = ? WHERE mailboxId = ? AND uid = ?",
                    arguments: [flags.seen, flags.flagged, batch.mailboxId, uid])
            }

            if !batch.vanishedUIDs.isEmpty {
                let gone = try StoredMessage
                    .filter(Column("mailboxId") == batch.mailboxId && batch.vanishedUIDs.contains(Column("uid"))).fetchAll(db)
                touched.formUnion(gone.map(\.conversationId))
                for message in gone { try message.delete(db) }
            }

            let highest = max(
                try Int64.fetchOne(db, sql: "SELECT MAX(uid) FROM message WHERE mailboxId = ?", arguments: [batch.mailboxId]) ?? 0, 0)
            try SyncState(
                mailboxId: batch.mailboxId, uidValidity: batch.uidValidity, uidNext: batch.uidNext,
                highestUID: highest, lastSyncedAt: .now
            ).save(db)
            try Self.refreshConversations(db, ids: touched)
        }
    }

    /// Threads by Message-ID references (RFC 5322), never by subject alone: a shared subject
    /// is not proof of a shared conversation.
    static func conversationId(for parsed: ParsedMessage, accountId: String, db: Database) throws -> String {
        let referenced = parsed.references + [parsed.inReplyTo].compactMap { $0 }
        if !referenced.isEmpty {
            let placeholders = databaseQuestionMarks(count: referenced.count)
            // A stored parent or ancestor.
            if let found = try String.fetchOne(
                db, sql: "SELECT conversationId FROM message WHERE accountId = ? AND messageIdHeader IN (\(placeholders)) LIMIT 1",
                arguments: StatementArguments([accountId] + referenced))
            { return found }
            // A sibling that references the same ancestor, even if the ancestor is not here.
            if let found = try String.fetchOne(
                db, sql: """
                    SELECT m.conversationId FROM messageReference r JOIN message m ON m.id = r.messageId
                    WHERE m.accountId = ? AND r.referencedId IN (\(placeholders)) LIMIT 1
                    """, arguments: StatementArguments([accountId] + referenced))
            { return found }
        }
        if let messageID = parsed.messageID {
            // The same message in another folder, or a reply that arrived before it.
            if let found = try String.fetchOne(
                db, sql: "SELECT conversationId FROM message WHERE accountId = ? AND messageIdHeader = ? LIMIT 1",
                arguments: [accountId, messageID])
            { return found }
            if let found = try String.fetchOne(
                db, sql: """
                    SELECT m.conversationId FROM messageReference r JOIN message m ON m.id = r.messageId
                    WHERE m.accountId = ? AND r.referencedId = ? LIMIT 1
                    """, arguments: [accountId, messageID])
            { return found }
            return "\(accountId):\(messageID)"
        }
        return "\(accountId):\(UUID().uuidString)"
    }

    /// Recomputes conversation summaries; `nil` refreshes all and drops empty ones.
    static func refreshConversations(_ db: Database, ids: Set<String>?) throws {
        let filter = ids.map { "WHERE conversationId IN (\(databaseQuestionMarks(count: $0.count)))" } ?? ""
        let arguments = ids.map { StatementArguments(Array($0)) } ?? StatementArguments()
        if let ids, ids.isEmpty { return }
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO conversation (id, accountId, subject, latestDate, messageCount)
                SELECT conversationId, accountId, (SELECT subject FROM message m2 WHERE m2.conversationId = message.conversationId ORDER BY date LIMIT 1),
                       MAX(date), COUNT(*)
                FROM message \(filter) GROUP BY conversationId
                """, arguments: arguments)
        try db.execute(sql: "DELETE FROM conversation WHERE id NOT IN (SELECT DISTINCT conversationId FROM message)")
    }

    // MARK: Reading

    public static func messagesRequest(role: MailboxRole?, accountId: String?, limit: Int) -> SQLRequest<StoredMessage> {
        var conditions: [String] = []
        var arguments: [any DatabaseValueConvertible] = []
        if let role {
            conditions.append("mailboxId IN (SELECT id FROM mailbox WHERE role = ?)")
            arguments.append(role.rawValue)
        }
        if let accountId {
            conditions.append("accountId = ?")
            arguments.append(accountId)
        }
        let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        return SQLRequest(sql: "SELECT * FROM message \(whereClause) ORDER BY date DESC LIMIT \(limit)", arguments: StatementArguments(arguments))
    }

    public func messages(role: MailboxRole?, accountId: String? = nil, limit: Int = 500) throws -> [StoredMessage] {
        try writer.read { try Self.messagesRequest(role: role, accountId: accountId, limit: limit).fetchAll($0) }
    }

    public func messages(mailboxId: Int64) throws -> [StoredMessage] {
        try writer.read { try StoredMessage.filter(Column("mailboxId") == mailboxId).order(Column("date").desc).fetchAll($0) }
    }

    /// Stored UIDs of a folder, ascending.
    public func uids(mailboxId: Int64) throws -> [Int64] {
        try writer.read { try Int64.fetchAll($0, sql: "SELECT uid FROM message WHERE mailboxId = ? ORDER BY uid", arguments: [mailboxId]) }
    }

    public func conversation(_ id: String) throws -> [StoredMessage] {
        try writer.read { try StoredMessage.filter(Column("conversationId") == id).order(Column("date")).fetchAll($0) }
    }

    public func conversations(accountId: String) throws -> [StoredConversation] {
        try writer.read { try StoredConversation.filter(Column("accountId") == accountId).order(Column("latestDate").desc).fetchAll($0) }
    }

    public func attachments(messageId: Int64) throws -> [StoredAttachment] {
        try writer.read { try StoredAttachment.filter(Column("messageId") == messageId).fetchAll($0) }
    }

    /// Full-text search with prefix matching on every word, newest first.
    public func search(_ text: String, accountId: String? = nil, limit: Int = 100) throws -> [StoredMessage] {
        guard let pattern = FTS5Pattern(matchingAllPrefixesIn: text) else { return [] }
        return try writer.read { db in
            var sql = """
                SELECT message.* FROM message JOIN messageSearch ON messageSearch.rowid = message.id
                WHERE messageSearch MATCH ?
                """
            var arguments: [any DatabaseValueConvertible] = [pattern]
            if let accountId {
                sql += " AND message.accountId = ?"
                arguments.append(accountId)
            }
            sql += " ORDER BY message.date DESC LIMIT \(limit)"
            return try StoredMessage.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
        }
    }

    // MARK: Interface snapshot

    /// Everything the interface lists, mapped to domain messages. HTML bodies stay in the
    /// database until a message is opened (`body(messageId:)`).
    public static func snapshot(_ db: Database, limit: Int) throws -> LibrarySnapshot {
        let accounts = try StoredAccount.order(Column("createdAt")).fetchAll(db)
        let roles = Dictionary(uniqueKeysWithValues: try StoredMailbox.fetchAll(db).compactMap { mailbox in mailbox.id.map { ($0, mailbox.role) } })
        let messages = try StoredMessage.fetchAll(
            db, sql: "SELECT id, accountId, mailboxId, uid, messageIdHeader, conversationId, subject, senderName, senderAddress, recipients, date, isSeen, isFlagged, size, preview, hasAttachments, bodyText, NULL AS bodyHTML, hasListUnsubscribe, isBulk FROM message ORDER BY date DESC LIMIT ?",
            arguments: [limit])
        let ids = messages.compactMap(\.id)
        let attachments = Dictionary(grouping: try StoredAttachment.filter(ids.contains(Column("messageId"))).fetchAll(db), by: \.messageId)
        let threads = Dictionary(uniqueKeysWithValues: try StoredConversation.fetchAll(db).map { ($0.id, $0.messageCount) })
        return LibrarySnapshot(
            accounts: accounts,
            messages: messages.map { message in
                message.domainMessage(
                    role: roles[message.mailboxId] ?? nil, attachments: attachments[message.id ?? 0] ?? [],
                    threadCount: threads[message.conversationId] ?? 1)
            })
    }

    /// Delivers a fresh snapshot on the main actor now and after every committed change.
    /// Keep the returned object alive for as long as updates are wanted.
    @MainActor
    public func observe(limit: Int = 2000, onError: @escaping @MainActor (any Error) -> Void, onChange: @escaping @MainActor (LibrarySnapshot) -> Void) -> AnyObject {
        ValueObservation.tracking { db in try Self.snapshot(db, limit: limit) }
            .start(in: writer, scheduling: .immediate, onError: onError, onChange: onChange)
    }

    /// The full body of one message, for the reader.
    public func body(messageId: Int64) throws -> MessageBody? {
        try writer.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT bodyText, bodyHTML FROM message WHERE id = ?", arguments: [messageId]) else { return nil }
            if let html: String = row["bodyHTML"] { return .html(html) }
            return .text(row["bodyText"] ?? "")
        }
    }

    // MARK: Drafts and labels

    @discardableResult
    public func saveDraft(_ draft: StoredDraft) throws -> StoredDraft {
        try writer.write { db in
            var draft = draft
            draft.updatedAt = .now
            try draft.save(db)
            return draft
        }
    }

    public func drafts(accountId: String) throws -> [StoredDraft] {
        try writer.read { try StoredDraft.filter(Column("accountId") == accountId).order(Column("updatedAt").desc).fetchAll($0) }
    }

    @discardableResult
    public func addLabel(_ name: String, accountId: String, colorIndex: Int = 0) throws -> StoredLabel {
        try writer.write { db in
            if let existing = try StoredLabel.filter(Column("accountId") == accountId && Column("name") == name).fetchOne(db) {
                return existing
            }
            var label = StoredLabel(id: nil, accountId: accountId, name: name, colorIndex: colorIndex)
            try label.insert(db)
            return label
        }
    }

    public func setLabel(_ labelId: Int64, on messageId: Int64, applied: Bool) throws {
        try writer.write { db in
            if applied {
                try db.execute(sql: "INSERT OR IGNORE INTO messageLabel (messageId, labelId) VALUES (?, ?)", arguments: [messageId, labelId])
            } else {
                try db.execute(sql: "DELETE FROM messageLabel WHERE messageId = ? AND labelId = ?", arguments: [messageId, labelId])
            }
        }
    }

    public func labels(messageId: Int64) throws -> [StoredLabel] {
        try writer.read { db in
            try StoredLabel.fetchAll(
                db, sql: "SELECT label.* FROM label JOIN messageLabel ON messageLabel.labelId = label.id WHERE messageLabel.messageId = ?",
                arguments: [messageId])
        }
    }
}

extension String {
    var collapsingSpaces: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
