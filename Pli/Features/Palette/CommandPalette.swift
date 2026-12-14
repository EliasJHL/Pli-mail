import MailEngine
import SwiftUI

/// ⌘K: one field for searching mail and running commands. Typing ">" switches to commands only.
struct CommandPaletteOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if model.isPaletteOpen {
            ZStack(alignment: .top) {
                // Dimmer in dark mode, so the mail behind never competes with command labels.
                Color.black.opacity(colorScheme == .dark ? 0.32 : 0.08)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
                CommandPalette(close: close)
                    .padding(.top, 72)
                    .transition(.scale(scale: 0.97, anchor: .top).combined(with: .opacity))
            }
            .transition(.opacity)
        }
    }

    private func close() {
        withAnimation(.snappy(duration: 0.18)) { model.isPaletteOpen = false }
        model.paletteQuery = ""
    }
}

private struct PaletteItem: Identifiable {
    enum Icon {
        case symbol(String, Color)
        case avatar(Contact)
    }

    let id: String
    let section: String
    let icon: Icon
    let title: String
    var subtitle: String?
    var shortcut: String?
    let run: () -> Void
}

private struct CommandPalette: View {
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    @State private var selection = 0
    @State private var hoverEnabled = false
    @State private var contentHeight: CGFloat = 0

    private var isCommandMode: Bool { model.paletteQuery.hasPrefix(">") }

    var body: some View {
        @Bindable var model = model
        let items = self.items
        VStack(spacing: 0) {
            HStack(spacing: Space.m + 2) {
                Image(systemName: isCommandMode ? "command" : "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .contentTransition(.symbolEffect(.replace))
                TextField(isCommandMode ? "Run a command" : "Search mail, or type > for commands", text: $model.paletteQuery)
                    .textFieldStyle(.plain)
                    .font(Typography.paletteField)
                    .focused($focused)
                    .onSubmit { run(items) }
                    .onKeyPress(.downArrow) { move(1, in: items) }
                    .onKeyPress(.upArrow) { move(-1, in: items) }
                    .onExitCommand(perform: close)
                KeyCap(text: "esc")
            }
            .padding(.horizontal, Space.xl)
            .frame(height: 54)

            Divider().opacity(0.7)

            if items.isEmpty {
                Text("No results for “\(model.paletteQuery)”")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index == 0 || items[index - 1].section != item.section {
                                    Text(item.section)
                                        .font(Typography.sectionHeader)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, Space.m + 2)
                                        .padding(.top, index == 0 ? Space.xs : Space.m + 2)
                                        .padding(.bottom, Space.xs)
                                }
                                PaletteRow(item: item, isSelected: index == selection)
                                    .id(item.id)
                                    .onHover { if $0 && hoverEnabled { selection = index } }
                                    .onTapGesture { item.run() }
                            }
                        }
                        .padding(Space.s)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .frame(height: min(max(contentHeight, 44), 400))
                    .onChange(of: selection) {
                        if items.indices.contains(selection) { proxy.scrollTo(items[selection].id) }
                    }
                }
            }

            Divider().opacity(0.7)

            HStack(spacing: Space.l) {
                footerHint("↑↓", "to move")
                footerHint("↩", "to open")
                Spacer()
                Text(isCommandMode ? "Commands" : "Type > for commands")
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.xl)
            .frame(height: 36)
        }
        .frame(width: 640)
        .floatingPanel()
        .onAppear {
            focused = true
            Task {
                // Ignore the hover that comes from the pointer already resting under the panel.
                try? await Task.sleep(for: .milliseconds(300))
                hoverEnabled = true
            }
        }
        .onChange(of: model.paletteQuery) { selection = 0 }
        .accessibilityAddTraits(.isModal)
    }

    private func footerHint(_ key: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            KeyCap(text: key)
            Text(text).font(Typography.caption).foregroundStyle(.secondary)
        }
    }

    private func move(_ delta: Int, in items: [PaletteItem]) -> KeyPress.Result {
        guard !items.isEmpty else { return .handled }
        selection = (selection + delta + items.count) % items.count
        return .handled
    }

    private func run(_ items: [PaletteItem]) {
        guard items.indices.contains(selection) else { return }
        items[selection].run()
    }

    // MARK: Results

    private var items: [PaletteItem] {
        let raw = model.paletteQuery.trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix(">") {
            return commandItems(matching: String(raw.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        guard !raw.isEmpty else {
            return Array(messageItems(for: model.messages.filter { $0.mailbox == .inbox }.sorted { $0.date > $1.date }).prefix(4))
                + commandItems(matching: "").prefix(5)
        }
        let query = SearchQuery(raw)
        let messages = model.messages.filter { $0.mailbox != .trash && query.matches($0) }.sorted { $0.date > $1.date }
        return Array(messageItems(for: messages).prefix(6)) + mailboxItems(matching: raw) + commandItems(matching: raw).prefix(4)
    }

    private func messageItems(for messages: [Message]) -> [PaletteItem] {
        messages.map { message in
            PaletteItem(
                id: "message-\(message.id)", section: String(localized: "Messages"), icon: .avatar(message.sender),
                title: message.subject,
                subtitle: message.sender.name + " · " + message.date.formatted(.relative(presentation: .named)),
                shortcut: nil
            ) {
                close()
                model.sidebarSelection = .mailbox(message.mailbox)
                model.selectedAccountID = nil
                model.scope = .all
                model.selectedMessageID = message.id
            }
        }
    }

    private func mailboxItems(matching text: String) -> [PaletteItem] {
        let folded = text.lowercased()
        let targets: [(SidebarItem, String, String, Color)] =
            Mailbox.allCases.map { (.mailbox($0), $0.title, $0.symbol, Color.accentColor) }
            + MessageTag.allCases.map { (.smart($0), $0.folderTitle, $0.symbol, $0.tint) }
        return targets.filter { $0.1.lowercased().hasPrefix(folded) }.map { item, title, symbol, tint in
            PaletteItem(
                id: "mailbox-\(title)", section: String(localized: "Go To"), icon: .symbol(symbol, tint), title: title
            ) {
                close()
                model.sidebarSelection = item
            }
        }
    }

    private func commandItems(matching text: String) -> [PaletteItem] {
        let folded = text.lowercased()
        return AppCommand.allCases
            .filter { model.canPerform($0) && $0 != .commandPalette }
            .filter { folded.isEmpty || model.title(for: $0).lowercased().contains(folded) }
            .map { command in
                PaletteItem(
                    id: "command-\(command.rawValue)", section: String(localized: "Commands"),
                    icon: .symbol(command.symbol, .secondary), title: model.title(for: command),
                    shortcut: command.shortcutLabel
                ) {
                    close()
                    model.perform(command)
                }
            }
    }
}

private struct PaletteRow: View {
    let item: PaletteItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: Space.m + 2) {
            Group {
                switch item.icon {
                case .symbol(let name, let tint):
                    Image(systemName: name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tint)
                case .avatar(let contact):
                    SenderAvatar(contact: contact, size: 22)
                }
            }
            .frame(width: 24, height: 24)

            Text(item.title).font(.system(size: 13)).lineLimit(1)
            if let subtitle = item.subtitle {
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: Space.m)
            if let shortcut = item.shortcut {
                KeyCap(text: shortcut)
            } else if isSelected {
                KeyCap(text: "↩")
            }
        }
        .padding(.horizontal, Space.m)
        .frame(height: 36)
        .background(
            isSelected ? Color.accentColor.opacity(0.15) : .clear,
            in: .rect(cornerRadius: Radius.control + 1, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
