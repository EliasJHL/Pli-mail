import Foundation
import MailEngine
import MailStore
import Testing

@testable import MailSync

/// An in-memory IMAP server.
actor FakeServer: MailServer {
    var folders: [String: (role: MailboxRole?, validity: Int64, messages: [Int64: IncomingMessage])]
    var fetchCalls = 0
    var failAfterFetches: Int?

    init(folders: [String: (role: MailboxRole?, validity: Int64, messages: [Int64: IncomingMessage])]) {
        self.folders = folders
    }

    func set(_ path: String, uid: Int64, _ message: IncomingMessage?) { folders[path]!.messages[uid] = message }
    func setValidity(_ path: String, _ validity: Int64) { folders[path]!.validity = validity }
    func failAfter(_ fetches: Int?) { failAfterFetches = fetches }

    func listMailboxes() async throws -> [DiscoveredMailbox] {
        folders.map { DiscoveredMailbox(path: $0.key, name: $0.key, role: $0.value.role, isSelectable: true) }
    }

    func examine(_ path: String) async throws -> MailboxStatus {
        let folder = folders[path]!
        return MailboxStatus(uidValidity: folder.validity, uidNext: (folder.messages.keys.max() ?? 0) + 1, exists: folder.messages.count)
    }

    func searchUIDs(from uid: Int64) async throws -> [Int64] {
        folders.values.first { $0.role == .inbox }!.messages.keys.filter { $0 >= uid }.sorted()
    }

    func fetchMessages(uids: [Int64]) async throws -> [IncomingMessage] {
        fetchCalls += 1
        if let limit = failAfterFetches, fetchCalls > limit { throw URLError(.networkConnectionLost) }
        let messages = folders.values.first { $0.role == .inbox }!.messages
        return uids.compactMap { messages[$0] }
    }

    func fetchFlags(from: Int64, to: Int64) async throws -> [Int64: MessageFlags] {
        folders.values.first { $0.role == .inbox }!.messages.filter { $0.key >= from && $0.key <= to }
            .mapValues { MessageFlags(seen: $0.isSeen, flagged: $0.isFlagged) }
    }

    func logout() async {}
}

func message(_ uid: Int64, seen: Bool = false) -> IncomingMessage {
    var parsed = ParsedMessage()
    parsed.messageID = "m\(uid)@example.com"
    parsed.subject = "Message \(uid)"
    parsed.from = Contact(name: "Ada", address: "ada@example.com")
    parsed.textBody = "Body \(uid)"
    parsed.date = Date(timeIntervalSince1970: 1_700_000_000 + Double(uid))
    return IncomingMessage(uid: uid, isSeen: seen, isFlagged: false, size: 10, internalDate: nil, parsed: parsed)
}

func setUp(messages: Int) throws -> (MailStore, FakeServer) {
    let store = try MailStore.inMemory()
    try store.save(StoredAccount(
        id: "a", name: "Test", address: "t@example.com", provider: "imap", paletteIndex: 0, monogram: "T",
        imapHost: "imap.example.com", imapPort: 993, username: "t", authMethod: "password"))
    let inbox = Dictionary(uniqueKeysWithValues: (1...Int64(messages)).map { ($0, message($0)) })
    let server = FakeServer(folders: ["INBOX": (.inbox, 1, inbox), "Notes": (nil, 1, [:])])
    return (store, server)
}

func inboxId(_ store: MailStore) throws -> Int64 {
    try store.mailboxes(accountId: "a").first { $0.role == .inbox }!.id!
}

@Suite struct MailSyncTests {
    @Test func initialSyncKeepsTheNewestWindowAndSkipsUnknownFolders() async throws {
        let (store, server) = try setUp(messages: 30)
        try await MailSynchronizer.sync(accountId: "a", store: store, server: server, initialWindow: 10, batchSize: 4)
        let uids = try store.uids(mailboxId: try inboxId(store))
        #expect(uids == Array(21...30))
        #expect(try store.mailboxes(accountId: "a").count == 2)
    }

    @Test func incrementalSyncFetchesOnlyNewMailAndAppliesFlagsAndDeletions() async throws {
        let (store, server) = try setUp(messages: 5)
        try await MailSynchronizer.sync(accountId: "a", store: store, server: server)
        await server.set("INBOX", uid: 6, message(6))
        await server.set("INBOX", uid: 2, nil)
        await server.set("INBOX", uid: 3, message(3, seen: true))
        let callsBefore = await server.fetchCalls

        try await MailSynchronizer.sync(accountId: "a", store: store, server: server)
        let inbox = try inboxId(store)
        #expect(try store.uids(mailboxId: inbox) == [1, 3, 4, 5, 6])
        #expect(try store.messages(mailboxId: inbox).first { $0.uid == 3 }!.isSeen)
        #expect(await server.fetchCalls == callsBefore + 1)
    }

    @Test func anInterruptedSyncResumesWithoutDuplicatesOrGaps() async throws {
        let (store, server) = try setUp(messages: 20)
        await server.failAfter(2)
        await #expect(throws: (any Error).self) {
            try await MailSynchronizer.sync(accountId: "a", store: store, server: server, batchSize: 5)
        }
        let inbox = try inboxId(store)
        #expect(try store.uids(mailboxId: inbox) == Array(1...10))  // two committed batches

        await server.failAfter(nil)
        try await MailSynchronizer.sync(accountId: "a", store: store, server: server, batchSize: 5)
        #expect(try store.uids(mailboxId: inbox) == Array(1...20))
    }

    @Test func cancellationStopsBetweenBatches() async throws {
        let (store, server) = try setUp(messages: 50)
        let task = Task {
            try await MailSynchronizer.sync(accountId: "a", store: store, server: server, batchSize: 5) { progress in
                if progress.fetched >= 10 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try store.uids(mailboxId: try inboxId(store)).count == 10)
    }

    @Test func uidValidityChangeRebuildsTheFolder() async throws {
        let (store, server) = try setUp(messages: 3)
        try await MailSynchronizer.sync(accountId: "a", store: store, server: server)
        await server.setValidity("INBOX", 2)
        try await MailSynchronizer.sync(accountId: "a", store: store, server: server)
        let inbox = try inboxId(store)
        #expect(try store.uids(mailboxId: inbox) == [1, 2, 3])
        #expect(try store.syncState(mailboxId: inbox)?.uidValidity == 2)
    }

    @Test func credentialsRoundTripThroughTheKeychain() throws {
        let credentials = CredentialStore(service: "app.pli.mac.tests.\(UUID().uuidString)")
        defer { try? credentials.delete(for: "a") }
        #expect(try credentials.secret(for: "a") == nil)
        try credentials.save("first", for: "a")
        try credentials.save("second", for: "a")
        #expect(try credentials.secret(for: "a") == "second")
        try credentials.delete(for: "a")
        #expect(try credentials.secret(for: "a") == nil)
    }
}
