import GRDB

/// Versioned schema. Migrations are append-only: never edit a shipped one.
enum Schema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.create(table: "account") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("address", .text).notNull()
                t.column("provider", .text).notNull()
                t.column("paletteIndex", .integer).notNull().defaults(to: 0)
                t.column("monogram", .text).notNull()
                t.column("imapHost", .text).notNull()
                t.column("imapPort", .integer).notNull()
                t.column("username", .text).notNull()
                t.column("authMethod", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "mailbox") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("accountId", .text).notNull().indexed().references("account", onDelete: .cascade)
                t.column("path", .text).notNull()
                t.column("name", .text).notNull()
                t.column("role", .text)
                t.column("isSelectable", .boolean).notNull().defaults(to: true)
                t.uniqueKey(["accountId", "path"])
            }

            try db.create(table: "syncState") { t in
                t.primaryKey("mailboxId", .integer).references("mailbox", onDelete: .cascade)
                t.column("uidValidity", .integer).notNull()
                t.column("uidNext", .integer).notNull()
                t.column("highestUID", .integer).notNull()
                t.column("lastSyncedAt", .datetime)
            }

            try db.create(table: "conversation") { t in
                t.primaryKey("id", .text)
                t.column("accountId", .text).notNull().indexed().references("account", onDelete: .cascade)
                t.column("subject", .text).notNull()
                t.column("latestDate", .datetime).notNull()
                t.column("messageCount", .integer).notNull()
            }

            try db.create(table: "message") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("accountId", .text).notNull().references("account", onDelete: .cascade)
                t.column("mailboxId", .integer).notNull().references("mailbox", onDelete: .cascade)
                t.column("uid", .integer).notNull()
                t.column("messageIdHeader", .text)
                t.column("conversationId", .text).notNull()
                t.column("subject", .text).notNull()
                t.column("senderName", .text).notNull()
                t.column("senderAddress", .text).notNull()
                t.column("recipients", .jsonText).notNull()
                t.column("date", .datetime).notNull()
                t.column("isSeen", .boolean).notNull()
                t.column("isFlagged", .boolean).notNull()
                t.column("size", .integer).notNull()
                t.column("preview", .text).notNull()
                t.column("hasAttachments", .boolean).notNull()
                t.column("bodyText", .text)
                t.column("bodyHTML", .text)
                t.column("hasListUnsubscribe", .boolean).notNull()
                t.column("isBulk", .boolean).notNull()
                // One row per server message per folder: re-syncing never duplicates.
                t.uniqueKey(["mailboxId", "uid"])
            }
            try db.create(index: "message_mailbox_date", on: "message", columns: ["mailboxId", "date"])
            try db.create(index: "message_account_date", on: "message", columns: ["accountId", "date"])
            try db.create(index: "message_conversation", on: "message", columns: ["conversationId"])
            try db.create(index: "message_header_id", on: "message", columns: ["accountId", "messageIdHeader"])

            // Message-ID → messages that reference it, to attach late parents and early replies.
            try db.create(table: "messageReference") { t in
                t.column("messageId", .integer).notNull().references("message", onDelete: .cascade)
                t.column("referencedId", .text).notNull()
                t.primaryKey(["messageId", "referencedId"])
            }
            try db.create(index: "messageReference_referenced", on: "messageReference", columns: ["referencedId"])

            try db.create(table: "attachment") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("messageId", .integer).notNull().indexed().references("message", onDelete: .cascade)
                t.column("filename", .text).notNull()
                t.column("contentType", .text).notNull()
                t.column("byteCount", .integer).notNull()
                t.column("contentId", .text)
                t.column("isInline", .boolean).notNull()
            }

            try db.create(table: "label") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("accountId", .text).notNull().references("account", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("colorIndex", .integer).notNull().defaults(to: 0)
                t.uniqueKey(["accountId", "name"])
            }
            try db.create(table: "messageLabel") { t in
                t.column("messageId", .integer).notNull().references("message", onDelete: .cascade)
                t.column("labelId", .integer).notNull().references("label", onDelete: .cascade)
                t.primaryKey(["messageId", "labelId"])
            }

            try db.create(table: "draft") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("accountId", .text).notNull().indexed().references("account", onDelete: .cascade)
                t.column("subject", .text).notNull()
                t.column("to", .jsonText).notNull()
                t.column("body", .text).notNull()
                t.column("replyToMessageId", .integer).references("message", onDelete: .setNull)
                t.column("updatedAt", .datetime).notNull()
            }

            // Full-text search, kept in sync with `message` by SQLite triggers.
            try db.create(virtualTable: "messageSearch", using: FTS5()) { t in
                t.synchronize(withTable: "message")
                t.tokenizer = .unicode61(diacritics: .remove)
                t.column("subject")
                t.column("senderName")
                t.column("senderAddress")
                t.column("bodyText")
            }
        }

        return migrator
    }
}
