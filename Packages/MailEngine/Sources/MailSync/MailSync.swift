import Foundation
import MailEngine
import MailStore
import MailTransport

/// What synchronization needs from a server. `IMAPClient` is the real one; tests use a fake.
public protocol MailServer: Sendable {
    func listMailboxes() async throws -> [DiscoveredMailbox]
    func examine(_ path: String) async throws -> MailboxStatus
    func searchUIDs(from uid: Int64) async throws -> [Int64]
    func fetchMessages(uids: [Int64]) async throws -> [IncomingMessage]
    func fetchFlags(from: Int64, to: Int64) async throws -> [Int64: MessageFlags]
    func logout() async
}

extension IMAPClient: MailServer {}

public struct SyncProgress: Sendable, Equatable {
    public var mailbox: String
    public var fetched: Int
    public var total: Int

    public init(mailbox: String, fetched: Int, total: Int) {
        self.mailbox = mailbox
        self.fetched = fetched
        self.total = total
    }
}

/// Copies one account's mail from server to store. Every step is committed with its sync
/// state, so cancelling or losing the connection at any point resumes cleanly next time.
public enum MailSynchronizer {
    /// Folders worth showing; `\All` would duplicate every message.
    static let syncedRoles: [MailboxRole] = [.inbox, .sent, .drafts, .archive, .junk, .trash]

    /// `inboxOnly` skips folder discovery and the other folders: the fast path when the server
    /// has just announced new mail.
    public static func sync(
        accountId: String, store: MailStore, server: any MailServer,
        initialWindow: Int = 200, batchSize: Int = 25, inboxOnly: Bool = false,
        progress: @Sendable (SyncProgress) -> Void = { _ in }
    ) async throws {
        let known = try store.mailboxes(accountId: accountId)
        let mailboxes = inboxOnly && known.contains { $0.role == .inbox }
            ? known : try store.syncMailboxes(accountId: accountId, try await server.listMailboxes())
        let roles = inboxOnly ? [.inbox] : syncedRoles
        let ordered = roles.compactMap { role in mailboxes.first { $0.role == role && $0.isSelectable } }
        for mailbox in ordered {
            try Task.checkCancellation()
            try await syncMailbox(mailbox, store: store, server: server, initialWindow: initialWindow, batchSize: batchSize, progress: progress)
        }
    }

    static func syncMailbox(
        _ mailbox: StoredMailbox, store: MailStore, server: any MailServer,
        initialWindow: Int, batchSize: Int, progress: @Sendable (SyncProgress) -> Void
    ) async throws {
        guard let mailboxId = mailbox.id else { return }
        let status = try await server.examine(mailbox.path)
        var state = try store.syncState(mailboxId: mailboxId)
        if let current = state, current.uidValidity != status.uidValidity {
            // The server renumbered the folder: stored UIDs no longer identify anything.
            try store.resetMailbox(mailboxId)
            state = nil
        }

        let highest = state?.highestUID ?? 0
        if highest > 0 {
            let stored = try store.uids(mailboxId: mailboxId)
            let flags = try await server.fetchFlags(from: stored.first ?? 1, to: highest)
            let vanished = stored.filter { flags[$0] == nil }
            try store.apply(MailboxBatch(
                mailboxId: mailboxId, uidValidity: status.uidValidity, uidNext: status.uidNext,
                messages: [], flagUpdates: flags, vanishedUIDs: vanished))
        }

        var newUIDs = try await server.searchUIDs(from: highest + 1).filter { $0 > highest }
        if state == nil { newUIDs = Array(newUIDs.suffix(initialWindow)) }
        if newUIDs.isEmpty, highest == 0 {
            try store.apply(MailboxBatch(mailboxId: mailboxId, uidValidity: status.uidValidity, uidNext: status.uidNext, messages: []))
        }

        var fetched = 0
        progress(SyncProgress(mailbox: mailbox.name, fetched: 0, total: newUIDs.count))
        for start in stride(from: 0, to: newUIDs.count, by: batchSize) {
            try Task.checkCancellation()
            let chunk = Array(newUIDs[start..<min(start + batchSize, newUIDs.count)])
            let messages = try await server.fetchMessages(uids: chunk)
            try store.apply(MailboxBatch(mailboxId: mailboxId, uidValidity: status.uidValidity, uidNext: status.uidNext, messages: messages))
            fetched += chunk.count
            progress(SyncProgress(mailbox: mailbox.name, fetched: fetched, total: newUIDs.count))
        }
    }
}
