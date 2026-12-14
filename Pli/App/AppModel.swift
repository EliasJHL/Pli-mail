import MailEngine
import SwiftUI

enum SidebarItem: Hashable {
    case mailbox(Mailbox)
    case flagged
    case smart(MessageTag)
    case label(String)
}

enum ListScope: Hashable {
    case all
    case category(InboxCategory)
}

enum ListFilter: String, CaseIterable, Hashable {
    case unread, flagged, attachments

    var title: String {
        switch self {
        case .unread: String(localized: "Unread")
        case .flagged: String(localized: "Flagged")
        case .attachments: String(localized: "With Attachments")
        }
    }

    var symbol: String {
        switch self {
        case .unread: "envelope.badge"
        case .flagged: "flag"
        case .attachments: "paperclip"
        }
    }
}

struct ComposeSeed: Codable, Hashable {
    enum Kind: String, Codable { case new, reply, replyAll, forward }
    var kind: Kind
    var messageID: Message.ID?
    var body: String?
    /// Each seed opens its own window.
    var id = UUID()
}

struct MessageSection: Identifiable {
    var id: String { title }
    var title: String
    var messages: [Message]
}

/// The state shared by every window. Real accounts come from the local database through
/// `library`; the demo mailbox lives only in memory and never mixes with them.
@Observable
final class AppModel {
    static let demoKey = "demo.enabled"

    let library: MailLibrary
    /// Showing the fictional demo mailbox instead of real accounts.
    private(set) var isDemo: Bool
    private var demoMessages: [Message]
    let ai = AIService()
    var isAccountSetupOpen = false
    /// Opens the setup sheet on this provider's form rather than the list.
    var setupProvider: AccountProvider?

    var accounts: [Account] { isDemo ? DemoMailbox.accounts : library.accounts }
    var labels: [String] { isDemo ? DemoMailbox.labels : [] }
    var messages: [Message] { isDemo ? demoMessages : library.messages }
    /// Real mail is read-only: nothing may change on the server yet.
    var canModify: Bool { isDemo }
    /// No account and no demo: the first-launch welcome.
    var showsWelcome: Bool { !isDemo && library.accounts.isEmpty && library.openError == nil }

    var selectedAccountID: Account.ID?
    var sidebarSelection: SidebarItem? = .mailbox(.inbox) {
        didSet { scope = .all }
    }
    var selectedMessageID: Message.ID? {
        didSet { if let selectedMessageID { markRead(selectedMessageID) } }
    }
    var scope: ListScope = .all
    var listQuery = ""
    var filters: Set<ListFilter> = []
    var searchFocusRequest = 0

    var isPaletteOpen = false
    var paletteQuery = ""
    var isAssistantOpen = false
    let assistant = AssistantConversation()

    var summaryStates: [Message.ID: SummaryState] = [:]
    var translatedMessageIDs: Set<Message.ID> = []
    var copiedCodeMessageID: Message.ID?
    var showsReplySuggestions = false
    /// Debug review only: asks the open composer to run a writing tool.
    var reviewWritingRequest: WritingTool?
    /// Debug review only: scrolls the reader to the last line of the message.
    var reviewScrollToEnd = 0
    /// Debug review only: applies the composer's pending proposal, through the Apply button's path.
    var reviewApplyProposal = 0

    /// Window services, handed over by the main window when it appears.
    var undoManager: UndoManager?
    var openWindow: OpenWindowAction?

    /// `demo` defaults to the saved choice; tests and review scenes force it.
    init(now: Date = .now, demo: Bool? = nil, library: MailLibrary? = nil) {
        demoMessages = DemoMailbox.messages(now: now)
        isDemo = demo ?? UserDefaults.standard.bool(forKey: Self.demoKey)
        self.library = library ?? MailLibrary(inMemory: PliApp.isHostingTests)
        self.library.onNewMessages = { [weak self] in self?.announce($0) }
        self.library.start()
    }

    func setDemo(_ demo: Bool) {
        guard demo != isDemo else { return }
        selectedMessageID = nil
        selectedAccountID = nil
        sidebarSelection = .mailbox(.inbox)
        isDemo = demo
        // Tests run inside the app: they must never change the user's saved choice.
        if !PliApp.isHostingTests { UserDefaults.standard.set(demo, forKey: Self.demoKey) }
    }

    /// New sign-in codes from real mail go to the notch, if the user wants them there.
    private func announce(_ arrived: [Message]) {
        guard !isDemo, UserDefaults.standard.object(forKey: NotchPreferences.enabledKey) as? Bool ?? true else { return }
        for message in arrived where message.mailbox == .inbox {
            guard let code = message.activeCode(), let account = account(message.accountID) else { continue }
            NotchController.shared.present(CodeAlert(sender: message.sender, account: account, code: code))
        }
    }

    // MARK: - Lookup

    func account(_ id: Account.ID) -> Account? { accounts.first { $0.id == id } }

    func message(_ id: Message.ID?) -> Message? {
        guard let id, let message = messages.first(where: { $0.id == id }) else { return nil }
        return isDemo ? message : library.hydrated(message)
    }

    var selectedMessage: Message? { message(selectedMessageID) }
    var selectedAccount: Account? { selectedAccountID.flatMap(account) }
    var isUnifiedView: Bool { selectedAccountID == nil }

    // MARK: - Lists

    private func inAccount(_ message: Message) -> Bool {
        selectedAccountID.map { message.accountID == $0 } ?? true
    }

    private func matches(_ message: Message, _ item: SidebarItem?) -> Bool {
        switch item {
        case .mailbox(let mailbox): message.mailbox == mailbox
        case .flagged: message.isFlagged && message.mailbox != .trash
        case .smart(let tag): message.tags.contains(tag) && message.mailbox == .inbox
        case .label(let label): message.labels.contains(label)
        case nil: false
        }
    }

    /// Messages for the sidebar selection and account, before the list's own scope and filters.
    var baseMessages: [Message] {
        messages.filter { inAccount($0) && matches($0, sidebarSelection) }
    }

    var showsScopeBar: Bool { sidebarSelection == .mailbox(.inbox) }

    var visibleMessages: [Message] {
        let query = SearchQuery(listQuery)
        return baseMessages.filter { message in
            if showsScopeBar, case .category(let category) = scope, message.category != category { return false }
            if filters.contains(.unread), !message.isUnread { return false }
            if filters.contains(.flagged), !message.isFlagged { return false }
            if filters.contains(.attachments), message.attachments.isEmpty { return false }
            return query.isEmpty || query.matches(message)
        }
        .sorted { $0.date > $1.date }
    }

    var sections: [MessageSection] {
        let calendar = Calendar.current
        let now = Date.now
        let grouped = Dictionary(grouping: visibleMessages) { message -> Int in
            if calendar.isDateInToday(message.date) { return 0 }
            if calendar.isDateInYesterday(message.date) { return 1 }
            if calendar.isDate(message.date, equalTo: now, toGranularity: .weekOfYear) { return 2 }
            return 3
        }
        let titles = [
            String(localized: "Today"), String(localized: "Yesterday"), String(localized: "This Week"),
            String(localized: "Earlier"),
        ]
        return grouped.keys.sorted().map { MessageSection(title: titles[$0], messages: grouped[$0] ?? []) }
    }

    func count(in scope: ListScope) -> Int {
        baseMessages.filter { message in
            guard case .category(let category) = scope else { return message.isUnread }
            return message.category == category && message.isUnread
        }.count
    }

    func unreadCount(_ item: SidebarItem) -> Int {
        messages.filter { inAccount($0) && matches($0, item) && $0.isUnread }.count
    }

    func unreadCount(account: Account) -> Int {
        messages.filter { $0.accountID == account.id && $0.mailbox == .inbox && $0.isUnread }.count
    }

    var listTitle: String {
        switch sidebarSelection {
        case .mailbox(.inbox): isUnifiedView ? String(localized: "All Inboxes") : (selectedAccount?.name ?? "")
        case .mailbox(let mailbox): mailbox.title
        case .flagged: String(localized: "Flagged")
        case .smart(let tag): tag.folderTitle
        case .label(let label): label
        case nil: ""
        }
    }

    var listSubtitle: String {
        let unread = visibleMessages.filter(\.isUnread).count
        let scopeText = isUnifiedView
            ? (accounts.count == 1 ? String(localized: "1 account") : String(localized: "\(accounts.count) accounts"))
            : (selectedAccount?.address ?? "")
        return unread > 0 ? "\(scopeText) · " + String(localized: "\(unread) unread") : scopeText
    }

    // MARK: - Actions (undoable where they change mail)

    func markRead(_ id: Message.ID) {
        guard canModify, let index = demoMessages.firstIndex(where: { $0.id == id }), demoMessages[index].isUnread else { return }
        demoMessages[index].isUnread = false
    }

    func setUnread(_ id: Message.ID, _ unread: Bool) {
        guard canModify, let index = demoMessages.firstIndex(where: { $0.id == id }) else { return }
        let previous = demoMessages[index].isUnread
        demoMessages[index].isUnread = unread
        registerUndo(unread ? "Mark as Unread" : "Mark as Read") { $0.setUnread(id, previous) }
    }

    func toggleFlag(_ id: Message.ID) {
        guard canModify, let index = demoMessages.firstIndex(where: { $0.id == id }) else { return }
        demoMessages[index].isFlagged.toggle()
        registerUndo("Flag") { $0.toggleFlag(id) }
    }

    func toggleLabel(_ label: String, on id: Message.ID) {
        guard canModify, let index = demoMessages.firstIndex(where: { $0.id == id }) else { return }
        if let at = demoMessages[index].labels.firstIndex(of: label) {
            demoMessages[index].labels.remove(at: at)
        } else {
            demoMessages[index].labels.append(label)
        }
        registerUndo(String(localized: "Label")) { $0.toggleLabel(label, on: id) }
    }

    func move(_ id: Message.ID, to mailbox: Mailbox) {
        guard canModify, let index = demoMessages.firstIndex(where: { $0.id == id }), demoMessages[index].mailbox != mailbox else { return }
        let previous = demoMessages[index].mailbox
        if selectedMessageID == id { selectedMessageID = neighbour(of: id) }
        withAnimation(.snappy) { demoMessages[index].mailbox = mailbox }
        registerUndo(String(localized: "Move to \(mailbox.title)")) { model in
            model.move(id, to: previous)
            model.selectedMessageID = id
        }
    }

    private func neighbour(of id: Message.ID) -> Message.ID? {
        let list = visibleMessages
        guard let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        if index + 1 < list.count { return list[index + 1].id }
        return index > 0 ? list[index - 1].id : nil
    }

    private func registerUndo(_ name: String, _ handler: @escaping @MainActor (AppModel) -> Void) {
        undoManager?.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { handler(model) } }
        undoManager?.setActionName(name)
    }

    func copyCode(for message: Message) {
        guard let code = message.verificationCode else { return }
        Clipboard.copySecret(code.value)
        withAnimation(.snappy) { copiedCodeMessageID = message.id }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if copiedCodeMessageID == message.id { withAnimation(.snappy) { copiedCodeMessageID = nil } }
        }
    }

    func compose(_ seed: ComposeSeed) {
        openWindow?(id: "composer", value: seed)
    }

    // MARK: - Summaries

    enum SummaryState: Equatable {
        case collapsed(DemoContent.Summary?)
        case generating(String)
        case ready(DemoContent.Summary)
    }

    func hasSummary(_ message: Message) -> Bool { DemoContent.summaries[message.id] != nil }

    /// Streams the summary into the card, as a real model would.
    func summarize(_ message: Message) {
        guard let summary = DemoContent.summaries[message.id] else { return }
        if case .ready = summaryStates[message.id] { return }
        withAnimation(.snappy) { summaryStates[message.id] = .generating("") }
        Task {
            do {
                for try await partial in ai.respond(to: .summarize(MessageContext(message))) {
                    summaryStates[message.id] = .generating(partial)
                }
                withAnimation(.snappy) { summaryStates[message.id] = .ready(summary) }
            } catch {
                withAnimation(.snappy) { summaryStates[message.id] = .collapsed(nil) }
            }
        }
    }

    func collapseSummary(_ message: Message) {
        guard case .ready(let summary) = summaryStates[message.id] else { return }
        withAnimation(.snappy) { summaryStates[message.id] = .collapsed(summary) }
    }

    func expandSummary(_ message: Message) {
        guard case .collapsed(let summary?) = summaryStates[message.id] else { return summarize(message) }
        withAnimation(.snappy) { summaryStates[message.id] = .ready(summary) }
    }
}
