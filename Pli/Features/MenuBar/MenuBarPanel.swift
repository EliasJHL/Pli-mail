import MailEngine
import SwiftUI

/// Pli in the menu bar: recent sign-in codes ready to copy, unread count, latest mail.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var refreshing = false
    @State private var updated = Date.now

    private var codes: [Message] {
        // Only codes still valid: an expired code is never offered for quick copy. Demo codes don't expire.
        model.messages.filter { $0.mailbox == .inbox && (model.isDemo ? $0.verificationCode : $0.activeCode()) != nil }
            .sorted { $0.date > $1.date }.prefix(3).map { $0 }
    }

    private var recent: [Message] {
        model.messages.filter { $0.mailbox == .inbox }.sorted { $0.date > $1.date }.prefix(5).map { $0 }
    }

    private var checking: Bool { model.isDemo ? refreshing : model.library.isSyncing }
    private var lastUpdate: Date? { model.isDemo ? updated : model.library.lastUpdated }

    private var unread: Int { model.messages.filter { $0.mailbox == .inbox && $0.isUnread }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            section("Sign-in Codes") {
                ForEach(codes) { CodeRow(message: $0) }
            }
            section("Recent") {
                ForEach(recent) { message in
                    RecentRow(message: message) { open(message) }
                }
            }
            footer
        }
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: Space.m) {
            Image(nsImage: Brand.appIcon)
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(Branding.name).font(.system(size: 13, weight: .semibold))
                Text(checking ? String(localized: "Checking for mail…")
                     : lastUpdate.map { String(localized: "Updated \($0.formatted(.relative(presentation: .named)))") }
                     ?? String(localized: "Not yet updated"))
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer()
            if unread > 0 {
                Text("\(unread) unread")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
            Button(action: refresh) {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(checking ? 360 : 0))
                    .animation(checking ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: checking)
            }
            .buttonStyle(.quiet)
            .help(model.isDemo ? "Check for Mail (demo)" : "Get New Mail")
            .disabled(checking || !model.canPerform(.getMail) && !model.isDemo)
        }
        .padding(.horizontal, Space.l + 2)
        .padding(.vertical, Space.m + 2)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(Typography.sectionHeader)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Space.l + 2)
                .padding(.top, Space.m + 2)
                .padding(.bottom, Space.xs)
            content()
        }
        .padding(.bottom, Space.xs)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }

    private var footer: some View {
        HStack(spacing: Space.s) {
            Button { openMain() } label: { Label("Open \(Branding.name)", systemImage: "macwindow") }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(.quiet)
                .help("Settings")
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(.quiet)
                .help("Quit \(Branding.name)")
        }
        .labelStyle(CompactLabelStyle())
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m + 2)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }

    private func refresh() {
        guard model.isDemo else { return model.perform(.getMail) }
        refreshing = true
        Task {
            try? await Task.sleep(for: .seconds(1))  // demo: nothing to fetch yet
            withAnimation(.snappy) {
                refreshing = false
                updated = .now
            }
        }
    }

    private func open(_ message: Message) {
        model.sidebarSelection = .mailbox(.inbox)
        model.selectedAccountID = nil
        model.selectedMessageID = message.id
        openMain()
    }

    private func openMain() {
        openWindow(id: "main")
        NSApp.activate()
    }
}

private struct CodeRow: View {
    let message: Message
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let copied = model.copiedCodeMessageID == message.id
        HStack(spacing: Space.m + 1) {
            SenderAvatar(contact: message.sender, size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(message.sender.name).font(.system(size: 12.5, weight: .medium))
                Text(message.date.formatted(.relative(presentation: .named)))
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let code = message.verificationCode {
                Text(code.grouped)
                    .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                    .tracking(1)
                Button { model.copyCode(for: message) } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(copied ? Color.green : Color.accentColor)
                        .frame(width: 26, height: 22)
                }
                .buttonStyle(.quiet)
                .help(copied ? "Copied" : "Copy code")
                .accessibilityLabel(Text(copied ? "Copied" : "Copy code \(code.value)"))
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.xs + 1)
        .background(hovering ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .padding(.horizontal, Space.xs)
        .onHover { hovering = $0 }
    }
}

private struct RecentRow: View {
    let message: Message
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m + 1) {
                ZStack { if message.isUnread { UnreadDot() } }.frame(width: 7)
                SenderAvatar(contact: message.sender, size: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(message.sender.name)
                        .font(.system(size: 12.5, weight: message.isUnread ? .semibold : .regular))
                        .lineLimit(1)
                    Text(message.subject).font(Typography.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: Space.s)
                Text(message.date.formatted(date: .omitted, time: .shortened))
                    .font(Typography.rowMeta)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, Space.s)
            .padding(.trailing, Space.l)
            .padding(.vertical, Space.xs + 1)
            .background(hovering ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.xs)
        .onHover { hovering = $0 }
    }
}

/// The menu bar item: an envelope and the unread count.
/// Monochrome, like the system's own items. The unread count is opt-in.
struct MenuBarLabel: View {
    static let showsUnreadKey = "menuBar.showsUnreadCount"

    let unread: Int
    @AppStorage(Self.showsUnreadKey) private var showsUnread = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "envelope")
            if showsUnread, unread > 0 { Text(unread, format: .number).monospacedDigit() }
        }
        .accessibilityLabel(Text("\(Branding.name), \(unread) unread"))
    }
}
