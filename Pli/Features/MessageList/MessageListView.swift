import MailEngine
import SwiftUI

extension EnvironmentValues {
    /// Set by the list from its own width, so every row makes the same choice.
    @Entry var compactRowBadges = false
}

enum ListDensity: String, CaseIterable {
    case standard, compact

    static let storageKey = "list.density"

    var title: String {
        switch self {
        case .standard: String(localized: "Standard")
        case .compact: String(localized: "Compact")
        }
    }
}

struct MessageListView: View {
    @Environment(AppModel.self) private var model

    @State private var compactBadges = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            ListHeader()
            list(selection: $model.selectedMessageID)
                .environment(\.compactRowBadges, compactBadges)
        }
        // Below this width, badges drop their words so previews stay readable.
        .onGeometryChange(for: Bool.self) { $0.size.width < 370 } action: { compactBadges = $0 }
        .background(Surface.list)
        .navigationTitle(model.listTitle)
        .navigationSubtitle(model.listSubtitle)
        .toolbar {
            ToolbarItem {
                FilterMenu()
            }
            ToolbarItem {
                Button { model.perform(.newMessage) } label: {
                    Label("New Message", systemImage: "square.and.pencil")
                }
                .buttonStyle(.glassProminent)
                .help("New Message (⌘N)")
            }
        }
    }

    private func list(selection: Binding<Message.ID?>) -> some View {
        List(selection: selection) {
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.messages) { message in
                        MessageRow(message: message)
                            .tag(message.id)
                            .listRowInsets(EdgeInsets(top: 0, leading: Space.s, bottom: 0, trailing: Space.s))
                            .listRowSeparatorTint(Color.separatorSoft)
                            .contextMenu { MessageContextMenu(message: message) }
                            .swipeActions(edge: .trailing) {
                                if model.canModify {
                                    Button(role: .destructive) { model.move(message.id, to: .trash) } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                    Button { model.move(message.id, to: .archive) } label: {
                                        Label("Archive", systemImage: "archivebox")
                                    }
                                    .tint(.indigo)
                                }
                            }
                            .swipeActions(edge: .leading) {
                                if model.canModify {
                                    Button { model.setUnread(message.id, !message.isUnread) } label: {
                                        Label(message.isUnread ? "Read" : "Unread", systemImage: "envelope.badge")
                                    }
                                    .tint(.blue)
                                }
                            }
                    }
                } header: {
                    Text(section.title)
                        .font(Typography.sectionHeader)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.visibleMessages.isEmpty {
                ContentUnavailableView {
                    Label("No Messages", systemImage: model.listQuery.isEmpty ? "tray" : "magnifyingglass")
                } description: {
                    Text(model.listQuery.isEmpty ? "Nothing here right now." : "Try fewer words, or another account.")
                }
            }
        }
    }
}

// MARK: - Header

private struct ListHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.m) {
            SearchField()
            if model.showsScopeBar { ScopeBar() }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.m + 2)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}

private struct SearchField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search, e.g. “unread from maya”", text: $model.listQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onExitCommand { model.listQuery = ""; focused = false }
            if model.listQuery.isEmpty {
                KeyCap(text: "⌘F")
            } else {
                Button { model.listQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear search"))
            }
        }
        .padding(.horizontal, Space.m + 1)
        .frame(height: 30)
        .background(Surface.raised, in: .rect(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? Color.accentColor.opacity(0.6) : Color.hairline, lineWidth: focused ? 1.5 : 0.5))
        .onChange(of: model.searchFocusRequest) { focused = true }
    }
}

/// Inbox tabs as compact segments, with unread counts.
private struct ScopeBar: View {
    @Environment(AppModel.self) private var model
    @Namespace private var selection

    private var scopes: [ListScope] { [.all] + InboxCategory.allCases.map(ListScope.category) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsCounts: true)
            bar(showsCounts: false)
            ScrollView(.horizontal) { bar(showsCounts: false) }.scrollIndicators(.hidden)
        }
    }

    private func bar(showsCounts: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(scopes, id: \.self) { scope in
                let isSelected = model.scope == scope
                let count = showsCounts ? model.count(in: scope) : 0
                Button {
                    withAnimation(.snappy(duration: 0.22)) { model.scope = scope }
                } label: {
                    HStack(spacing: 4) {
                        Text(title(scope)).lineLimit(1).fixedSize()
                        if count > 0 {
                            Text(count, format: .number)
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        }
                    }
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Surface.raised)
                                .shadow(color: .black.opacity(0.07), radius: 1.5, y: 0.5)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.hairline, lineWidth: 0.5))
                                .matchedGeometryEffect(id: "scope", in: selection)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(2)
        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 8, style: .continuous))
    }

    private func title(_ scope: ListScope) -> String {
        switch scope {
        case .all: String(localized: "All")
        case .category(let category): category.title
        }
    }
}

private struct FilterMenu: View {
    @Environment(AppModel.self) private var model
    @AppStorage(ListDensity.storageKey) private var density = ListDensity.standard

    var body: some View {
        Menu {
            ForEach(ListFilter.allCases, id: \.self) { filter in
                Toggle(isOn: Binding(
                    get: { model.filters.contains(filter) },
                    set: { isOn in
                        if isOn { model.filters.insert(filter) } else { model.filters.remove(filter) }
                    }
                )) {
                    Label(filter.title, systemImage: filter.symbol)
                }
            }
            if !model.filters.isEmpty {
                Divider()
                Button("Clear Filters") { model.filters.removeAll() }
            }
            Divider()
            Picker("Density", selection: $density) {
                ForEach(ListDensity.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            Label(
                "Filter",
                systemImage: model.filters.isEmpty
                    ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
        .help("Filter and Density")
    }
}

// MARK: - Row

struct MessageRow: View {
    let message: Message
    @Environment(AppModel.self) private var model
    @Environment(\.backgroundProminence) private var prominence
    @AppStorage(ListDensity.storageKey) private var density = ListDensity.standard
    @Environment(\.compactRowBadges) private var compactBadges
    @State private var hovering = false

    var body: some View {
        let account = model.isUnifiedView ? model.account(message.accountID) : nil
        let compact = density == .compact
        HStack(alignment: .top, spacing: compact ? Space.m : Space.m + 2) {
            ZStack {
                if message.isUnread { UnreadDot() }
            }
            .frame(width: 8, height: compact ? 26 : 18)

            SenderAvatar(contact: message.sender, size: compact ? 26 : 34, account: account)
                .padding(.top, compact ? 0 : 1)

            VStack(alignment: .leading, spacing: compact ? 1.5 : 2.5) {
                headerLine
                if compact {
                    HStack(spacing: Space.s) {
                        badge(iconOnly: true)
                        Text("\(Text(message.subject).font(Typography.rowSubject(unread: message.isUnread)))  \(Text(previewText).foregroundStyle(.secondary).font(Typography.rowPreview))")
                            .lineLimit(1)
                    }
                } else {
                    Text(message.subject)
                        .font(Typography.rowSubject(unread: message.isUnread))
                        .lineLimit(1)
                    detailLine(iconOnly: compactBadges)
                        .padding(.top, 1)
                }
            }
        }
        .padding(.vertical, compact ? Space.s + 1 : Space.m + 2)
        .padding(.trailing, Space.xs)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .listRowBackground(
            RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous)
                .fill(hovering ? Color.primary.opacity(0.04) : .clear)
                .padding(.horizontal, Space.xs))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var headerLine: some View {
        HStack(spacing: Space.xs + 1) {
            Text(message.sender.name)
                .font(Typography.rowSender(unread: message.isUnread))
                .foregroundStyle(message.isUnread || prominence == .increased ? Color.primary : Color.primary.opacity(0.88))
                .lineLimit(1)
            if message.threadCount > 1 {
                Text(message.threadCount, format: .number)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(height: 14)
                    .background(Color.quietFill, in: Capsule())
            }
            Spacer(minLength: Space.xs)
            if !message.attachments.isEmpty {
                Image(systemName: "paperclip").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            }
            if message.isFlagged {
                Image(systemName: "flag.fill").font(.system(size: 10))
                    .foregroundStyle(prominence == .increased ? Color.white : Color.orange)
            }
            Text(timeText)
                .font(Typography.rowMeta)
                .foregroundStyle(message.isUnread && prominence != .increased ? Color.accentColor : Color.secondary)
                .fixedSize()
                .layoutPriority(1)
        }
    }

    private func detailLine(iconOnly: Bool) -> some View {
        HStack(spacing: Space.s) {
            badge(iconOnly: iconOnly)
            Text(previewText)
                .font(Typography.rowPreview)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func badge(iconOnly: Bool) -> some View {
        if let code = message.verificationCode {
            CodeChip(code: code, showsAction: !iconOnly)
        } else if let tag = primaryTag {
            TagBadge(tag: tag, iconOnly: iconOnly)
        }
    }

    private var previewText: String { message.previewWithoutCode }

    /// One badge per row: the tag that best explains why this message matters.
    private var primaryTag: MessageTag? {
        [MessageTag.needsReply, .security, .travel, .receipt, .newsletter].first { message.tags.contains($0) }
    }

    private var timeText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(message.date) { return message.date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(message.date) { return String(localized: "Yesterday") }
        if calendar.isDate(message.date, equalTo: .now, toGranularity: .weekOfYear) {
            return message.date.formatted(.dateTime.weekday(.abbreviated))
        }
        return message.date.formatted(.dateTime.day().month(.abbreviated))
    }

    private var accessibilityText: Text {
        Text("\(message.isUnread ? String(localized: "Unread. ") : "")\(message.sender.name). \(message.subject). \(timeText)")
    }
}

struct MessageContextMenu: View {
    let message: Message
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Reply", systemImage: "arrowshape.turn.up.left") {
            model.compose(ComposeSeed(kind: .reply, messageID: message.id))
        }
        Button("Forward", systemImage: "arrowshape.turn.up.right") {
            model.compose(ComposeSeed(kind: .forward, messageID: message.id))
        }
        Divider()
        if message.verificationCode != nil {
            Button("Copy Sign-in Code", systemImage: "key") { model.copyCode(for: message) }
            Divider()
        }
        // Real mail is read-only for now.
        Group {
            Button(message.isUnread ? "Mark as Read" : "Mark as Unread", systemImage: "envelope.badge") {
                model.setUnread(message.id, !message.isUnread)
            }
            Button(message.isFlagged ? "Unflag" : "Flag", systemImage: "flag") { model.toggleFlag(message.id) }
            Divider()
            Button("Archive", systemImage: "archivebox") { model.move(message.id, to: .archive) }
            Button("Move to Junk", systemImage: "xmark.bin") { model.move(message.id, to: .junk) }
            Button("Delete", systemImage: "trash", role: .destructive) { model.move(message.id, to: .trash) }
        }
        .disabled(!model.canModify)
    }
}
