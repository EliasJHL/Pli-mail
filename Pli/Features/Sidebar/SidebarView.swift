import MailEngine
import SwiftUI

/// Custom rows rather than a `List`, so selection can carry Pli's accent and weight in every focus state;
/// keyboard navigation and accessibility traits are provided explicitly.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    private let mailboxes: [Mailbox] = [.inbox, .snoozed, .drafts, .sent, .archive, .junk, .trash]
    private let smartTags: [MessageTag] = [.needsReply, .code, .receipt, .travel, .newsletter, .security]
    static let labelColors: [String: Color] = ["Projects": .blue, "Family": .pink, "Taxes 2026": .green]

    private var order: [SidebarItem] {
        mailboxes.map(SidebarItem.mailbox) + [.flagged] + smartTags.map(SidebarItem.smart) + model.labels.map(SidebarItem.label)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(mailboxes, id: \.self) { mailbox in
                    SidebarRow(
                        item: .mailbox(mailbox),
                        title: mailbox == .inbox && model.isUnifiedView ? String(localized: "All Inboxes") : mailbox.title,
                        icon: .symbol(mailbox.symbol, nil), sidebarFocused: focused)
                }
                SidebarRow(item: .flagged, title: String(localized: "Flagged"), icon: .symbol("flag", .orange), sidebarFocused: focused)

                SectionTitle("Smart Folders")
                ForEach(smartTags, id: \.self) { tag in
                    SidebarRow(item: .smart(tag), title: tag.folderTitle, icon: .symbol(tag.sidebarSymbol, tag.tint), sidebarFocused: focused)
                }

                if !model.labels.isEmpty { SectionTitle("Labels") }
                ForEach(model.labels, id: \.self) { label in
                    SidebarRow(item: .label(label), title: label, icon: .dot(Self.labelColors[label] ?? .gray), sidebarFocused: focused)
                }
            }
            .padding(.horizontal, Space.m + 2)
            .padding(.bottom, Space.l)
        }
        .scrollIndicators(.automatic)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .safeAreaInset(edge: .top, spacing: 0) { AccountStrip() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.isDemo { DemoFooter() } else { SyncFooter() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Mailboxes"))
    }

    private func move(_ delta: Int) -> KeyPress.Result {
        let items = order
        let index = model.sidebarSelection.flatMap(items.firstIndex(of:)) ?? 0
        model.sidebarSelection = items[(index + delta + items.count) % items.count]
        return .handled
    }
}

private struct SectionTitle: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(Typography.sectionHeader)
            .foregroundStyle(.secondary)
            .padding(.leading, Space.m)
            .padding(.top, Space.xl + 2)
            .padding(.bottom, Space.xs + 1)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRow: View {
    enum Icon {
        case symbol(String, Color?)
        case dot(Color)
    }

    let item: SidebarItem
    let title: String
    let icon: Icon
    let sidebarFocused: Bool
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let selected = model.sidebarSelection == item
        let count = model.unreadCount(item)
        let showsCount = count > 0 && item != .mailbox(.trash) && item != .mailbox(.junk)
        Button {
            model.sidebarSelection = item
        } label: {
            HStack(spacing: Space.m + 1) {
                iconView(selected: selected)
                    .frame(width: 20, height: 20)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: Space.s)
                if showsCount {
                    Text(count, format: .number)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                }
            }
            .padding(.horizontal, Space.m)
            .frame(height: 28)
            .background(background(selected: selected), in: .rect(cornerRadius: Radius.control + 1, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
        .accessibilityLabel(Text(showsCount ? "\(title), \(count) unread" : title))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func background(selected: Bool) -> Color {
        if selected { return Color.accentColor.opacity(sidebarFocused ? 0.2 : 0.13) }
        return hovering ? Color.primary.opacity(0.05) : .clear
    }

    @ViewBuilder private func iconView(selected: Bool) -> some View {
        switch icon {
        case .symbol(let name, let tint):
            Image(systemName: name)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(tint ?? (selected ? Color.accentColor : Color.secondary))
        case .dot(let color):
            Circle().fill(color.gradient).frame(width: 9, height: 9)
        }
    }
}

/// Every account as a coloured tile; the first tile shows them all together.
private struct AccountStrip: View {
    @Environment(AppModel.self) private var model
    private let tile: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m + 2) {
            HStack(spacing: 14) {
                AllAccountsTile(accounts: model.accounts, size: tile, isSelected: model.isUnifiedView)
                    .onTapGesture { select(nil) }
                    .help("All Accounts")
                ForEach(model.accounts) { account in
                    AccountTile(
                        account: account, size: tile, isSelected: model.selectedAccountID == account.id,
                        unreadCount: model.unreadCount(account: account)
                    )
                    .contentShape(.rect)
                    .onTapGesture { select(account.id) }
                    .help("\(account.name) — \(account.address)")
                    .accessibilityAddTraits(model.selectedAccountID == account.id ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(account.id) }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, Space.s)
            .padding(.leading, 2)

            VStack(alignment: .leading, spacing: 1) {
                Text(model.selectedAccount?.name ?? String(localized: "All Accounts"))
                    .font(.system(size: 12.5, weight: .semibold))
                Text(model.selectedAccount?.address ?? (model.accounts.count == 1 ? String(localized: "1 account") : String(localized: "\(model.accounts.count) accounts, one inbox")))
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .contentTransition(.opacity)
        }
        .padding(.horizontal, Space.xl + 2)
        .padding(.bottom, Space.l)
    }

    private func select(_ id: Account.ID?) {
        withAnimation(.snappy(duration: 0.2)) { model.selectedAccountID = id }
    }
}

/// A mosaic of every account's colour: "all of them", without a generic glyph.
private struct AllAccountsTile: View {
    let accounts: [Account]
    let size: CGFloat
    let isSelected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        shape
            .fill(Color.primary.opacity(0.06))
            .overlay(shape.strokeBorder(Color.hairline, lineWidth: 0.5))
            .overlay {
                let colors = accounts.prefix(4).map(\.color)
                Grid(horizontalSpacing: 2.5, verticalSpacing: 2.5) {
                    GridRow { ForEach(colors.prefix(2).indices, id: \.self) { swatch(colors[$0]) } }
                    GridRow { ForEach(colors.dropFirst(2).indices, id: \.self) { swatch(colors[$0]) } }
                }
            }
            .frame(width: size, height: size)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: size * 0.3 + 3.5, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .padding(-3.5)
                }
            }
            .contentShape(.rect)
            .accessibilityElement()
            .accessibilityLabel(Text("All Accounts"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 7.5, height: 7.5)
    }
}

/// States plainly that nothing here is real mail yet.
private struct DemoFooter: View {
    var body: some View {
        HStack(spacing: Space.s + 1) {
            Image(systemName: "flask")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Demo mailbox")
                .font(Typography.captionStrong)
            Text("· fictional, offline")
                .font(Typography.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, Space.xl + 2)
        .padding(.vertical, Space.m + 2)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}
