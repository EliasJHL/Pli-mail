import Foundation
import GRDB
import MailEngine
import Testing

@testable import MailStore

func account(_ id: String) -> StoredAccount {
    StoredAccount(
        id: id, name: id, address: "\(id)@example.com", provider: "imap", paletteIndex: 0, monogram: "T",
        imapHost: "imap.example.com", imapPort: 993, username: "\(id)@example.com", authMethod: "password")
}

func incoming(uid: Int64, id: String, subject: String = "Hello", inReplyTo: String? = nil, references: [String] = [], seen: Bool = false) -> IncomingMessage {
    var parsed = ParsedMessage()
    parsed.messageID = id
    parsed.inReplyTo = inReplyTo
    parsed.references = references
    parsed.subject = subject
    parsed.from = Contact(name: "Ada", address: "ada@example.com")
    parsed.textBody = "Body of \(subject) with gazpacho"
    parsed.date = Date(timeIntervalSince1970: 1_700_000_000 + Double(uid) * 60)
    return IncomingMessage(uid: uid, isSeen: seen, isFlagged: false, size: 100, internalDate: nil, parsed: parsed)
}

func storeWithInbox(_ accountIds: [String] = ["a"]) throws -> (MailStore, [String: Int64]) {
    let store = try MailStore.inMemory()
    var inboxes: [String: Int64] = [:]
    for id in accountIds {
        try store.save(account(id))
        let mailboxes = try store.syncMailboxes(accountId: id, [
            DiscoveredMailbox(path: "INBOX", name: "Inbox", role: .inbox, isSelectable: true),
            DiscoveredMailbox(path: "Sent", name: "Sent", role: .sent, isSelectable: true),
        ])
        inboxes[id] = mailboxes.first { $0.role == .inbox }!.id!
    }
    return (store, inboxes)
}

@Suite struct MailStoreTests {
    @Test func reapplyingABatchNeverDuplicates() throws {
        let (store, inboxes) = try storeWithInbox()
        let batch = MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 7, uidNext: 3, messages: [
            incoming(uid: 1, id: "m1"), incoming(uid: 2, id: "m2"),
        ])
        try store.apply(batch)
        try store.apply(batch)  // a retried pass after an interruption
        #expect(try store.messages(mailboxId: inboxes["a"]!).count == 2)
        #expect(try store.syncState(mailboxId: inboxes["a"]!)?.highestUID == 2)
    }

    @Test func aFailedBatchLeavesNothingBehind() throws {
        let (store, inboxes) = try storeWithInbox()
        // The second write fails mid-transaction: neither the messages nor the sync state may persist.
        #expect(throws: (any Error).self) {
            try store.writer.write { db in
                try db.execute(sql: "INSERT INTO syncState (mailboxId, uidValidity, uidNext, highestUID) VALUES (?, 1, 1, 1)", arguments: [inboxes["a"]!])
                try db.execute(sql: "INSERT INTO message (accountId) VALUES ('a')")  // violates NOT NULL
            }
        }
        #expect(try store.syncState(mailboxId: inboxes["a"]!) == nil)
    }

    @Test func accountsAreIsolatedAndDeletionCascades() throws {
        let (store, inboxes) = try storeWithInbox(["a", "b"])
        try store.apply(MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 1, uidNext: 2, messages: [incoming(uid: 1, id: "shared")]))
        try store.apply(MailboxBatch(mailboxId: inboxes["b"]!, uidValidity: 1, uidNext: 2, messages: [incoming(uid: 1, id: "shared")]))
        let a = try store.messages(role: .inbox, accountId: "a")
        let b = try store.messages(role: .inbox, accountId: "b")
        // The same Message-ID in two accounts never shares a conversation.
        #expect(a.first?.conversationId != b.first?.conversationId)

        try store.deleteAccount("a")
        #expect(try store.messages(role: nil).map(\.accountId) == ["b"])
        #expect(try store.mailboxes(accountId: "a").isEmpty)
        #expect(try store.conversations(accountId: "a").isEmpty)
    }

    @Test func threadsByReferencesInAnyArrivalOrder() throws {
        let (store, inboxes) = try storeWithInbox()
        let inbox = inboxes["a"]!
        // The reply arrives first, then an unrelated message with the same subject, then the parent.
        try store.apply(MailboxBatch(mailboxId: inbox, uidValidity: 1, uidNext: 4, messages: [
            incoming(uid: 1, id: "reply", subject: "Re: Plan", inReplyTo: "root", references: ["root"]),
            incoming(uid: 2, id: "other", subject: "Re: Plan"),
            incoming(uid: 3, id: "root", subject: "Plan"),
        ]))
        let byId = Dictionary(uniqueKeysWithValues: try store.messages(mailboxId: inbox).map { ($0.messageIdHeader!, $0) })
        #expect(byId["reply"]!.conversationId == byId["root"]!.conversationId)
        #expect(byId["other"]!.conversationId != byId["root"]!.conversationId)
        #expect(try store.conversation(byId["root"]!.conversationId).count == 2)
    }

    @Test func flagUpdatesAndVanishedMessagesApply() throws {
        let (store, inboxes) = try storeWithInbox()
        let inbox = inboxes["a"]!
        try store.apply(MailboxBatch(mailboxId: inbox, uidValidity: 1, uidNext: 3, messages: [incoming(uid: 1, id: "m1"), incoming(uid: 2, id: "m2")]))
        try store.apply(MailboxBatch(mailboxId: inbox, uidValidity: 1, uidNext: 3, messages: [], flagUpdates: [1: MessageFlags(seen: true, flagged: true)], vanishedUIDs: [2]))
        let messages = try store.messages(mailboxId: inbox)
        #expect(messages.count == 1)
        #expect(messages[0].isSeen && messages[0].isFlagged)
        #expect(try store.conversations(accountId: "a").count == 1)
    }

    @Test func uidValidityResetClearsTheMailbox() throws {
        let (store, inboxes) = try storeWithInbox()
        let inbox = inboxes["a"]!
        try store.apply(MailboxBatch(mailboxId: inbox, uidValidity: 1, uidNext: 2, messages: [incoming(uid: 1, id: "m1")]))
        try store.resetMailbox(inbox)
        #expect(try store.messages(mailboxId: inbox).isEmpty)
        #expect(try store.syncState(mailboxId: inbox) == nil)
    }

    @Test func removedFoldersTakeTheirMailWithThem() throws {
        let (store, inboxes) = try storeWithInbox()
        try store.apply(MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 1, uidNext: 2, messages: [incoming(uid: 1, id: "m1")]))
        try store.syncMailboxes(accountId: "a", [DiscoveredMailbox(path: "Sent", name: "Sent", role: .sent, isSelectable: true)])
        #expect(try store.messages(role: nil).isEmpty)
    }

    @Test func fullTextSearchIgnoresAccentsAndMatchesPrefixes() throws {
        let (store, inboxes) = try storeWithInbox()
        try store.apply(MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 1, uidNext: 3, messages: [
            incoming(uid: 1, id: "m1", subject: "Réunion budget"), incoming(uid: 2, id: "m2", subject: "Lunch"),
        ]))
        #expect(try store.search("reunion").map(\.subject) == ["Réunion budget"])
        #expect(try store.search("gazp").count == 2)
        #expect(try store.search("").isEmpty)
    }

    @Test func draftsAndLabelsPersist() throws {
        let (store, inboxes) = try storeWithInbox()
        try store.apply(MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 1, uidNext: 2, messages: [incoming(uid: 1, id: "m1")]))
        let message = try store.messages(mailboxId: inboxes["a"]!)[0]
        let label = try store.addLabel("Travel", accountId: "a")
        #expect(try store.addLabel("Travel", accountId: "a").id == label.id)
        try store.setLabel(label.id!, on: message.id!, applied: true)
        #expect(try store.labels(messageId: message.id!).map(\.name) == ["Travel"])

        var draft = try store.saveDraft(StoredDraft(accountId: "a", subject: "Hi", to: [Contact(name: "Bo", address: "bo@example.com")], body: "Draft"))
        draft.body = "Edited"
        try store.saveDraft(draft)
        #expect(try store.drafts(accountId: "a").map(\.body) == ["Edited"])
    }

    @Test func onDiskStoreReopensWithItsData() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)/Mail.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let store = try MailStore.onDisk(at: url)
            try store.save(account("a"))
        }
        #expect(try MailStore.onDisk(at: url).accounts().map(\.id) == ["a"])
    }
}

@Suite struct SnapshotTests {
    @Test func snapshotMapsToDomainMessagesWithoutHTML() throws {
        let (store, inboxes) = try storeWithInbox()
        var html = incoming(uid: 1, id: "h", subject: "Your code")
        html.parsed.textBody = nil
        html.parsed.htmlBody = "<p>Your verification code is <b>482913</b>.</p>"
        try store.apply(MailboxBatch(mailboxId: inboxes["a"]!, uidValidity: 1, uidNext: 2, messages: [html]))

        let snapshot = try store.writer.read { try MailStore.snapshot($0, limit: 10) }
        let message = try #require(snapshot.messages.first)
        #expect(message.mailbox == .inbox && message.isUnread)
        #expect(message.tags.contains(.code))
        #expect(message.verificationCode?.value == "482913")
        // HTML-only mail is still searchable by its text.
        #expect(try store.search("verification").count == 1)
        // The reader gets the real HTML.
        let id = try #require(StoredMessage.storeID(message.id))
        #expect(try store.body(messageId: id) == .html("<p>Your verification code is <b>482913</b>.</p>"))
    }
}
