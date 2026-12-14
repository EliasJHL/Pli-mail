import MailEngine
import SwiftUI

/// The single registry of user commands. Menus, the command palette and shortcuts all read it,
/// so a command can never exist in one place and be missing from another.
enum AppCommand: String, CaseIterable, Identifiable {
    case newMessage, reply, replyAll, forward
    case archive, delete, junk, toggleUnread, toggleFlag
    case summarize, translate, copyCode
    case commandPalette, assistant, search, goToInbox
    case getMail, addAccount, toggleDemo
    case simulateCode, componentGallery

    var id: String { rawValue }

    enum Group { case compose, message, intelligence, view, mailbox, demo }

    var group: Group {
        switch self {
        case .newMessage, .reply, .replyAll, .forward: .compose
        case .archive, .delete, .junk, .toggleUnread, .toggleFlag, .copyCode: .message
        case .summarize, .translate: .intelligence
        case .commandPalette, .assistant, .search, .goToInbox: .view
        case .getMail, .addAccount, .toggleDemo: .mailbox
        case .simulateCode, .componentGallery: .demo
        }
    }

    var title: String {
        switch self {
        case .newMessage: String(localized: "New Message")
        case .reply: String(localized: "Reply")
        case .replyAll: String(localized: "Reply All")
        case .forward: String(localized: "Forward")
        case .archive: String(localized: "Archive")
        case .delete: String(localized: "Delete")
        case .junk: String(localized: "Move to Junk")
        case .toggleUnread: String(localized: "Mark as Unread")
        case .toggleFlag: String(localized: "Flag")
        case .summarize: String(localized: "Summarize")
        case .translate: String(localized: "Translate")
        case .copyCode: String(localized: "Copy Sign-in Code")
        case .commandPalette: String(localized: "Command Palette")
        case .assistant: String(localized: "Pli Intelligence")
        case .search: String(localized: "Search Messages")
        case .goToInbox: String(localized: "Go to Inbox")
        case .getMail: String(localized: "Get New Mail")
        case .addAccount: String(localized: "Add Account…")
        case .toggleDemo: String(localized: "Explore Demo Mailbox")
        case .simulateCode: String(localized: "Simulate Incoming Code")
        case .componentGallery: String(localized: "Component Gallery")
        }
    }

    var symbol: String {
        switch self {
        case .newMessage: "square.and.pencil"
        case .reply: "arrowshape.turn.up.left"
        case .replyAll: "arrowshape.turn.up.left.2"
        case .forward: "arrowshape.turn.up.right"
        case .archive: "archivebox"
        case .delete: "trash"
        case .junk: "xmark.bin"
        case .toggleUnread: "envelope.badge"
        case .toggleFlag: "flag"
        case .summarize: "text.line.3.summary"
        case .translate: "translate"
        case .copyCode: "key"
        case .commandPalette: "command"
        case .assistant: "sparkles"
        case .search: "magnifyingglass"
        case .goToInbox: "tray"
        case .getMail: "arrow.clockwise"
        case .addAccount: "person.crop.circle.badge.plus"
        case .toggleDemo: "flask"
        case .simulateCode: "rectangle.topthird.inset.filled"
        case .componentGallery: "square.grid.2x2"
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .newMessage: KeyboardShortcut("n")
        case .reply: KeyboardShortcut("r")
        case .replyAll: KeyboardShortcut("r", modifiers: [.command, .shift])
        case .forward: KeyboardShortcut("f", modifiers: [.command, .shift])
        case .archive: KeyboardShortcut("a", modifiers: [.command, .control])
        case .delete: KeyboardShortcut(.delete)
        case .junk: KeyboardShortcut("j", modifiers: [.command, .shift])
        case .toggleUnread: KeyboardShortcut("u", modifiers: [.command, .shift])
        case .toggleFlag: KeyboardShortcut("l", modifiers: [.command, .shift])
        case .summarize: KeyboardShortcut("s", modifiers: [.command, .option])
        case .translate: KeyboardShortcut("t", modifiers: [.command, .control])
        case .copyCode: KeyboardShortcut("c", modifiers: [.command, .shift])
        case .commandPalette: KeyboardShortcut("k")
        case .assistant: KeyboardShortcut("j")
        case .search: KeyboardShortcut("f")
        case .goToInbox: KeyboardShortcut("1")
        case .getMail: KeyboardShortcut("n", modifiers: [.command, .shift])
        case .addAccount, .toggleDemo: nil
        case .simulateCode: KeyboardShortcut("c", modifiers: [.command, .control, .option])
        case .componentGallery: KeyboardShortcut("g", modifiers: [.command, .option])
        }
    }

    /// "⌃⌘A", for key caps in the palette.
    var shortcutLabel: String? {
        guard let shortcut else { return nil }
        var label = ""
        if shortcut.modifiers.contains(.control) { label += "⌃" }
        if shortcut.modifiers.contains(.option) { label += "⌥" }
        if shortcut.modifiers.contains(.shift) { label += "⇧" }
        if shortcut.modifiers.contains(.command) { label += "⌘" }
        switch shortcut.key {
        case .delete: label += "⌫"
        case .return: label += "↩"
        default: label += String(shortcut.key.character).uppercased()
        }
        return label
    }
}

extension AppModel {
    func canPerform(_ command: AppCommand) -> Bool {
        switch command {
        case .reply, .replyAll, .forward: selectedMessage != nil
        // Real accounts are read-only until changes to server mail are approved.
        case .archive, .delete, .junk, .toggleUnread, .toggleFlag: selectedMessage != nil && canModify
        case .getMail: !isDemo && !library.accounts.isEmpty
        case .addAccount: library.store != nil
        case .summarize: selectedMessage.map(hasSummary) ?? false
        case .translate: selectedMessage.map { DemoContent.translations[$0.id] != nil } ?? false
        case .copyCode: selectedMessage?.verificationCode != nil
        default: true
        }
    }

    func title(for command: AppCommand) -> String {
        switch command {
        case .toggleUnread where selectedMessage?.isUnread == true: String(localized: "Mark as Read")
        case .toggleFlag where selectedMessage?.isFlagged == true: String(localized: "Unflag")
        case .translate where selectedMessage.map { translatedMessageIDs.contains($0.id) } == true:
            String(localized: "Show Original")
        case .toggleDemo where isDemo: String(localized: "Leave Demo Mailbox")
        default: command.title
        }
    }

    func perform(_ command: AppCommand) {
        isPaletteOpen = false
        let message = selectedMessage
        switch command {
        case .newMessage: compose(ComposeSeed(kind: .new))
        case .reply: compose(ComposeSeed(kind: .reply, messageID: message?.id))
        case .replyAll: compose(ComposeSeed(kind: .replyAll, messageID: message?.id))
        case .forward: compose(ComposeSeed(kind: .forward, messageID: message?.id))
        case .archive: message.map { move($0.id, to: .archive) }
        case .delete: message.map { move($0.id, to: .trash) }
        case .junk: message.map { move($0.id, to: .junk) }
        case .toggleUnread: message.map { setUnread($0.id, !$0.isUnread) }
        case .toggleFlag: message.map { toggleFlag($0.id) }
        case .summarize: message.map(summarize)
        case .translate:
            if let message {
                withAnimation(.snappy) {
                    if translatedMessageIDs.contains(message.id) { translatedMessageIDs.remove(message.id) }
                    else { translatedMessageIDs.insert(message.id) }
                }
            }
        case .copyCode: message.map(copyCode)
        case .commandPalette: withAnimation(.snappy(duration: 0.22)) { isPaletteOpen = true }
        case .assistant: withAnimation(.snappy) { isAssistantOpen.toggle() }
        case .search: searchFocusRequest += 1
        case .goToInbox: sidebarSelection = .mailbox(.inbox)
        case .getMail: library.syncNow()
        case .addAccount: isAccountSetupOpen = true
        case .toggleDemo: setDemo(!isDemo)
        case .simulateCode: NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
        case .componentGallery: openWindow?(id: "gallery")
        }
    }
}

/// Menu bar commands, generated from the registry.
struct PliCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(Branding.name)") { model.openWindow?(id: "about") }
        }
        CommandGroup(replacing: .newItem) { button(.newMessage) }
        CommandGroup(after: .newItem) {
            Divider()
            button(.getMail)
            button(.addAccount)
        }
        CommandGroup(after: .sidebar) {
            button(.commandPalette)
            button(.assistant)
            button(.search)
            Divider()
        }
        CommandMenu("Message") {
            ForEach([AppCommand.reply, .replyAll, .forward], content: button)
            Divider()
            ForEach([AppCommand.archive, .delete, .junk], content: button)
            Divider()
            ForEach([AppCommand.toggleUnread, .toggleFlag, .copyCode], content: button)
            Divider()
            ForEach([AppCommand.summarize, .translate], content: button)
        }
        CommandMenu("Go") { button(.goToInbox) }
        CommandMenu("Demo") {
            button(.toggleDemo)
            Divider()
            button(.simulateCode)
            button(.componentGallery)
        }
    }

    private func button(_ command: AppCommand) -> some View {
        Button {
            model.perform(command)
        } label: {
            Label(model.title(for: command), systemImage: command.symbol)
        }
        .keyboardShortcut(command.shortcut)
        .disabled(!model.canPerform(command))
    }
}
