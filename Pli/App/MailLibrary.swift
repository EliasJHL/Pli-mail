import Foundation
import MailEngine
import MailStore
import MailSync
import MailTransport
import Network
import SwiftUI

/// Real accounts: the local database the interface reads, and the synchronization that fills it.
/// Never touches the demo mailbox, which lives only in memory.
@Observable
final class MailLibrary {
    enum SyncStatus: Equatable {
        case idle
        case syncing(SyncProgress?)
        case upToDate(Date)
        case offline
        case signInFailed
        case failed(String, retryAt: Date)
    }

    private(set) var accounts: [Account] = []
    private(set) var messages: [Message] = []
    private(set) var status: [Account.ID: SyncStatus] = [:]
    private(set) var isOnline = true
    /// Set when the database cannot be opened; the interface shows it instead of mail.
    private(set) var openError: String?

    @ObservationIgnored let store: MailStore?
    @ObservationIgnored private let credentials = CredentialStore(service: (Bundle.main.bundleIdentifier ?? "app.pli.mac") + ".accounts")
    @ObservationIgnored private var observation: AnyObject?
    @ObservationIgnored private var storedAccounts: [Account.ID: StoredAccount] = [:]
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var running: Set<Account.ID> = []
    @ObservationIgnored private var pendingInbox: Set<Account.ID> = []
    @ObservationIgnored private var watchers: [Account.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var bodies: [Message.ID: MessageBody] = [:]
    @ObservationIgnored private var knownIDs: Set<Message.ID>?
    /// Called with messages that arrived while Pli was running.
    @ObservationIgnored var onNewMessages: ([Message]) -> Void = { _ in }

    static let refreshInterval: Duration = .seconds(5 * 60)

    var isSyncing: Bool {
        status.values.contains { if case .syncing = $0 { true } else { false } }
    }

    var lastUpdated: Date? {
        status.values.compactMap { if case .upToDate(let date) = $0 { date } else { nil } }.max()
    }

    @ObservationIgnored private let autoSync: Bool

    /// `autoSync: false` keeps the library offline-only: no network, no schedule (review and tests).
    init(inMemory: Bool = false, autoSync: Bool = true) {
        self.autoSync = autoSync
        do {
            store = inMemory
                ? try MailStore.inMemory()
                : try MailStore.onDisk(at: URL.applicationSupportDirectory.appending(path: "\(Branding.name)/Mail.sqlite"))
        } catch {
            store = nil
            openError = error.localizedDescription
        }
    }

    /// Starts observing the database, the network and the refresh schedule.
    func start() {
        guard let store, observation == nil else { return }
        observation = store.observe(
            onError: { [weak self] in self?.openError = $0.localizedDescription },
            onChange: { [weak self] in self?.apply($0) })
        guard autoSync else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(online: online) }
        }
        monitor.start(queue: .main)
        scheduleSync(after: .zero)
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        storedAccounts = Dictionary(uniqueKeysWithValues: snapshot.accounts.map { ($0.id, $0) })
        for (id, watcher) in watchers where storedAccounts[id] == nil {
            watcher.cancel()
            watchers[id] = nil
        }
        accounts = snapshot.accounts.map {
            Account(id: $0.id, name: $0.name, address: $0.address, provider: MailProvider(rawValue: $0.provider) ?? .imap,
                    paletteIndex: $0.paletteIndex, monogram: $0.monogram)
        }
        messages = snapshot.messages
        let ids = Set(snapshot.messages.map(\.id))
        if let knownIDs {
            let arrived = snapshot.messages.filter { !knownIDs.contains($0.id) }
            if !arrived.isEmpty { onNewMessages(arrived) }
        }
        knownIDs = ids
    }

    /// The message with its full body, loaded on demand for the reader.
    func hydrated(_ message: Message) -> Message {
        guard let id = StoredMessage.storeID(message.id), let store else { return message }
        var full = message
        if let cached = bodies[message.id] {
            full.body = cached
        } else if let body = try? store.body(messageId: id) {
            bodies[message.id] = body
            full.body = body
        }
        return full
    }

    // MARK: Accounts

    struct NewAccount {
        var provider: AccountProvider
        var name: String
        var address: String
        /// An app password, a Bridge password or a server password. Empty with OAuth.
        var password: String
        var host: String
        var port: Int
        var username: String
        /// Set when the provider's own sign-in page was used instead of a password.
        var tokens: OAuthTokens?
    }

    enum SetupError: LocalizedError {
        case incomplete
        case duplicate
        case signIn(String)
        case connection(String)
        case unavailable

        var errorDescription: String? {
            switch self {
            case .incomplete: String(localized: "Fill in every field.")
            case .duplicate: String(localized: "This account is already added.")
            case .signIn(let reason): String(localized: "Sign-in failed. \(reason)")
            case .connection(let reason): String(localized: "Couldn't connect. \(reason)")
            case .unavailable: String(localized: "The mail database is unavailable.")
            }
        }
    }

    /// Signs in once to check the credentials, then saves the account and starts syncing.
    /// Read-only: nothing on the server changes.
    func add(_ new: NewAccount) async throws {
        guard let store else { throw SetupError.unavailable }
        let address = new.address.trimmingCharacters(in: .whitespaces).lowercased()
        let host = (new.provider.host ?? new.host).trimmingCharacters(in: .whitespaces)
        guard address.contains("@"), new.tokens != nil || !new.password.isEmpty, !host.isEmpty,
            let port = UInt16(exactly: new.port)
        else { throw SetupError.incomplete }
        guard !storedAccounts.values.contains(where: { $0.address == address }) else { throw SetupError.duplicate }

        let usernames = new.tokens == nil ? new.provider.usernames(address: address, entered: new.username) : [address]
        var lastError: (any Error)?
        for username in usernames {
            do {
                let client = try await IMAPClient.connect(host: host, port: port)
                do {
                    if let tokens = new.tokens {
                        try await client.login(username: username, accessToken: tokens.accessToken)
                    } else {
                        try await client.login(username: username, password: new.password)
                    }
                    _ = try await client.listMailboxes()
                    await client.logout()
                } catch {
                    await client.logout()
                    throw error
                }
                let account = StoredAccount(
                    id: UUID().uuidString, name: new.name.isEmpty ? address : new.name, address: address,
                    provider: new.provider.mailProvider.rawValue, paletteIndex: storedAccounts.count % AccountPalette.colors.count,
                    monogram: String((new.name.isEmpty ? address : new.name).prefix(1)).uppercased(),
                    imapHost: host, imapPort: Int(port), username: username, authMethod: new.tokens == nil ? "password" : "oauth2")
                try credentials.save(try new.tokens.map(Self.encode) ?? new.password, for: account.id)
                do {
                    try store.save(account)
                } catch {
                    try? credentials.delete(for: account.id)
                    throw error
                }
                if autoSync { scheduleSync(after: .zero) }
                return
            } catch TransportError.authenticationFailed(let reason) {
                lastError = SetupError.signIn(reason)
            } catch let error as TransportError {
                throw SetupError.connection(Self.describe(error))
            }
        }
        throw lastError ?? SetupError.incomplete
    }

    /// Forgets the account on this Mac: its mail, its folders and its Keychain item.
    func remove(_ id: Account.ID) {
        try? store?.deleteAccount(id)
        try? credentials.delete(for: id)
        status[id] = nil
    }

    // MARK: Synchronization

    func syncNow() { scheduleSync(after: .zero) }

    private func networkChanged(online: Bool) {
        let regained = online && !isOnline
        isOnline = online
        if !online {
            for id in storedAccounts.keys where !running.contains(id) { status[id] = .offline }
        } else if regained {
            failures = 0
            scheduleSync(after: .zero)
        }
    }

    private func scheduleSync(after delay: Duration) {
        schedule?.cancel()
        schedule = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.syncAll()
        }
    }

    private func syncAll() async {
        guard isOnline else {
            for id in storedAccounts.keys { status[id] = .offline }
            return scheduleSync(after: Self.refreshInterval)
        }
        var failed = false
        await withTaskGroup(of: Bool.self) { group in
            for account in storedAccounts.values where !running.contains(account.id) {
                group.addTask { await self.sync(account) }
            }
            for await ok in group where !ok { failed = true }
        }
        failures = failed ? failures + 1 : 0
        // Retry sooner after a failure, backing off up to the normal interval.
        let delay: Duration = failed ? min(.seconds(30 * (1 << min(failures - 1, 4))), Self.refreshInterval) : Self.refreshInterval
        for (id, state) in status {
            if case .failed(let reason, _) = state { status[id] = .failed(reason, retryAt: .now + TimeInterval(delay.components.seconds)) }
        }
        scheduleSync(after: delay)
    }

    /// One pass for one account. Returns false when it should be retried.
    /// `inboxOnly` is the fast path taken when the server announces new mail.
    private func sync(_ account: StoredAccount, inboxOnly: Bool = false) async -> Bool {
        guard let store else { return false }
        guard !running.contains(account.id) else {
            // A pass is already running; check the inbox again right after it.
            pendingInbox.insert(account.id)
            return true
        }
        running.insert(account.id)
        defer {
            running.remove(account.id)
            if pendingInbox.remove(account.id) != nil { Task { _ = await sync(account, inboxOnly: true) } }
        }
        if !inboxOnly { status[account.id] = .syncing(nil) }
        do {
            let client = try await signedInClient(account)
            do {
                try await MailSynchronizer.sync(accountId: account.id, store: store, server: client, inboxOnly: inboxOnly) { progress in
                    guard !inboxOnly else { return }
                    Task { @MainActor [weak self] in self?.status[account.id] = .syncing(progress) }
                }
                await client.logout()
            } catch {
                await client.logout()
                throw error
            }
            status[account.id] = .upToDate(.now)
            watch(account)
            return true
        } catch is CancellationError {
            status[account.id] = .idle
            return true
        } catch TransportError.authenticationFailed, OAuthError.reauthenticate {
            // Retrying a rejected password only risks locking the account.
            status[account.id] = .signInFailed
            return true
        } catch {
            status[account.id] = isOnline ? .failed(Self.describe(error), retryAt: .now) : .offline
            return false
        }
    }

    #if DEBUG
        /// Review only: shows a synchronization state without a server.
        func reviewSet(_ state: SyncStatus, for id: Account.ID, online: Bool = true) {
            status[id] = state
            isOnline = online
        }
    #endif

    /// A connection signed in with the account's password or OAuth token.
    private func signedInClient(_ account: StoredAccount) async throws -> IMAPClient {
        guard let secret = try credentials.secret(for: account.id) else { throw TransportError.authenticationFailed("") }
        let accessToken = account.authMethod == "oauth2" ? try await freshAccessToken(account, secret: secret) : nil
        let client = try await IMAPClient.connect(host: account.imapHost, port: UInt16(account.imapPort))
        do {
            if let accessToken {
                try await client.login(username: account.username, accessToken: accessToken)
            } else {
                try await client.login(username: account.username, password: secret)
            }
            return client
        } catch {
            await client.logout()
            throw error
        }
    }

    // MARK: Push

    /// One connection per account waits in IDLE on the inbox; the server wakes it as soon as
    /// mail arrives, and only the inbox is fetched. The periodic pass still covers other folders.
    private func watch(_ account: StoredAccount) {
        guard autoSync, watchers[account.id] == nil, let store else { return }
        watchers[account.id] = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self else { return }
                guard self.isOnline, self.status[account.id] != .signInFailed,
                    let inbox = try? store.mailboxes(accountId: account.id).first(where: { $0.role == .inbox })
                else {
                    try? await Task.sleep(for: .seconds(30))
                    continue
                }
                do {
                    let client = try await self.signedInClient(account)
                    _ = try await client.examine(inbox.path)
                    failures = 0
                    // Servers drop idle clients after about 30 minutes; renew well before.
                    while !Task.isCancelled {
                        if try await client.idle(for: .seconds(9 * 60)) { _ = await self.sync(account, inboxOnly: true) }
                    }
                    await client.logout()
                } catch {
                    failures += 1
                    try? await Task.sleep(for: .seconds(min(300, 5 << min(failures, 6))))
                }
            }
        }
    }

    /// The stored access token, refreshed first if it is about to expire.
    private func freshAccessToken(_ account: StoredAccount, secret: String) async throws -> String {
        guard var tokens = try? JSONDecoder().decode(OAuthTokens.self, from: Data(secret.utf8)),
            let config = AccountProvider.oauth(for: MailProvider(rawValue: account.provider))
        else { throw OAuthError.reauthenticate }
        if tokens.needsRefresh() {
            tokens = try await OAuth.refresh(tokens, config: config)
            try credentials.save(try Self.encode(tokens), for: account.id)
        }
        return tokens.accessToken
    }

    static func encode(_ tokens: OAuthTokens) throws -> String {
        String(decoding: try JSONEncoder().encode(tokens), as: UTF8.self)
    }

    static func describe(_ error: any Error) -> String {
        switch error as? TransportError {
        case .untrustedServer: String(localized: "The server's certificate isn't trusted.")
        case .timedOut: String(localized: "The server stopped responding.")
        case .closed: String(localized: "The server closed the connection.")
        case .connectionFailed(let reason): reason
        case .authenticationFailed(let reason), .commandFailed(let reason), .protocolError(let reason): reason
        case nil: error.localizedDescription
        }
    }
}

/// Providers offered when adding an account, with what each one actually requires.
enum AccountProvider: String, CaseIterable, Identifiable {
    case iCloud, gmail, outlook, fastmail, imap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iCloud: "iCloud Mail"
        case .gmail: "Gmail"
        case .outlook: "Outlook.com"
        case .fastmail: "Fastmail"
        case .imap: String(localized: "Other IMAP Account")
        }
    }

    var mailProvider: MailProvider {
        switch self {
        case .iCloud: .iCloud
        case .gmail: .gmail
        case .outlook: .outlook
        case .fastmail: .fastmail
        case .imap: .imap
        }
    }

    var host: String? {
        switch self {
        case .iCloud: "imap.mail.me.com"
        case .gmail: "imap.gmail.com"
        case .outlook: "outlook.office365.com"
        case .fastmail: "imap.fastmail.com"
        case .imap: nil
        }
    }

    var defaultPort: Int { 993 }

    /// Sign-in through the provider's own page, when this build has a client ID for it.
    var oauth: OAuthConfiguration? { Self.oauth(for: mailProvider) }

    static func oauth(for provider: MailProvider?) -> OAuthConfiguration? {
        let key = switch provider {
        case .gmail: "PliGoogleClientID"
        case .outlook: "PliMicrosoftClientID"
        default: ""
        }
        guard let id = Bundle.main.object(forInfoDictionaryKey: key) as? String, !id.isEmpty else { return nil }
        return provider == .gmail ? .google(clientID: id) : .microsoft(clientID: id)
    }

    /// Outlook.com accepts only OAuth; Gmail also takes an app password when 2-Step Verification is on.
    var acceptsPassword: Bool { self != .outlook }

    /// Where the provider explains how to create the password Pli needs.
    var passwordHelp: URL? {
        switch self {
        case .iCloud: URL(string: "https://support.apple.com/102654")
        case .gmail: URL(string: "https://support.google.com/accounts/answer/185833")
        case .fastmail: URL(string: "https://www.fastmail.help/hc/en-us/articles/360058752854")
        default: nil
        }
    }

    /// iCloud usually wants the name before the @, sometimes the full address.
    func usernames(address: String, entered: String) -> [String] {
        switch self {
        case .iCloud: [String(address.prefix { $0 != "@" }), address]
        case .imap: [entered.isEmpty ? address : entered]
        default: [address]
        }
    }
}
