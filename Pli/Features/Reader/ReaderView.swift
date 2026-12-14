import MailEngine
import SwiftUI
import UniformTypeIdentifiers

struct ReaderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let message = model.selectedMessage {
                MessageReader(message: message)
                    .id(message.id)
            } else {
                ContentUnavailableView(
                    "No Message Selected", systemImage: "envelope.open",
                    description: Text("Choose a message, or press ⌘K to find one."))
            }
        }
        .background(Surface.reader)
        .toolbar { ReaderToolbar() }
    }
}

private struct MessageReader: View {
    let message: Message
    @Environment(AppModel.self) private var model

    var body: some View {
        // The reply controls are a footer, not an overlay: every line can scroll fully into view.
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ReaderHeader(message: message)
                        ContextStrip(message: message)
                            .padding(.top, Space.xl)
                        VStack(alignment: .leading, spacing: Space.xl + 2) {
                            if model.hasSummary(message) || model.summaryStates[message.id] != nil {
                                SummaryCard(message: message)
                            }
                            if let code = message.verificationCode {
                                CodeCard(message: message, code: code)
                            }
                            MessageBodyView(message: message)
                            if !message.attachments.isEmpty {
                                AttachmentSection(attachments: message.attachments)
                            }
                        }
                        .padding(.top, Space.xl + 2)
                        Color.clear.frame(height: 1).id("message-end")
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, Space.xxxl + 4)
                    .padding(.top, Space.xxl + 2)
                    .padding(.bottom, Space.xxxl)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: model.reviewScrollToEnd) {
                    withAnimation(.snappy) { proxy.scrollTo("message-end", anchor: .bottom) }
                }
            }
            ReplyBar(message: message)
        }
    }
}

// MARK: - Header

private struct ReaderHeader: View {
    let message: Message
    @Environment(AppModel.self) private var model

    var body: some View {
        let account = model.account(message.accountID)
        VStack(alignment: .leading, spacing: 0) {
            Text(message.subject)
                .font(Typography.readerSubject)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            let tags = message.tags.subtracting([.code]).sorted { $0.rawValue < $1.rawValue }
            if !tags.isEmpty || !message.labels.isEmpty || message.threadCount > 1 {
                HStack(spacing: Space.s) {
                    ForEach(tags, id: \.self) { TagBadge(tag: $0) }
                    ForEach(message.labels, id: \.self) { label in
                        HStack(spacing: 4) {
                            Circle().fill(SidebarView.labelColors[label] ?? .gray).frame(width: 6, height: 6)
                            Text(label)
                        }
                        .font(Typography.badge)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Color.quietFill, in: .rect(cornerRadius: Radius.badge, style: .continuous))
                    }
                    if message.threadCount > 1 {
                        Label("\(message.threadCount) messages", systemImage: "bubble.left.and.bubble.right")
                            .labelStyle(CompactLabelStyle())
                            .font(Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, Space.m + 1)
            }

            HStack(alignment: .center, spacing: Space.l) {
                SenderAvatar(contact: message.sender, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text(message.sender.name).font(Typography.readerSender)
                        Text(message.sender.address)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        Text("to").foregroundStyle(.tertiary)
                        Text(message.recipients.map { $0.address == DemoMailbox.me.address ? String(localized: "me") : $0.name }
                            .formatted(.list(type: .and)))
                        if let account {
                            Text("·").foregroundStyle(.tertiary)
                            AccountTile(account: account, size: 12, showsProvider: false)
                            Text(account.name)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: Space.m)
                Text(message.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(Typography.rowMeta)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                HStack(spacing: 0) {
                    Button { model.toggleFlag(message.id) } label: {
                        Image(systemName: message.isFlagged ? "flag.fill" : "flag")
                            .foregroundStyle(message.isFlagged ? Color.orange : Color.secondary)
                    }
                    .help(message.isFlagged ? "Unflag" : "Flag")
                    .disabled(!model.canModify)
                    Menu {
                        MessageContextMenu(message: message)
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(.secondary)
                    }
                    .menuIndicator(.hidden)
                    .menuStyle(.button)
                    .fixedSize()
                    .help("More")
                }
                .buttonStyle(.quiet)
                .font(.system(size: 12.5, weight: .medium))
            }
            .padding(.top, Space.xl)
        }
    }
}

// MARK: - Context strip

/// What Pli did to this message, and what you can do with it. Only verified behaviour is stated.
private struct ContextStrip: View {
    let message: Message
    @Environment(AppModel.self) private var model
    @State private var showsRemote = false
    @State private var showsUnsubscribe = false
    @State private var unsubscribed = false

    var body: some View {
        let remote = message.remoteResources
        HStack(spacing: Space.xs) {
            Button { showsRemote.toggle() } label: {
                Label {
                    Text(remote.isEmpty
                        ? String(localized: "No remote content")
                        : String(localized: "\(remote.count) remote images blocked"))
                } icon: {
                    Image(systemName: remote.isEmpty ? "checkmark.shield" : "shield.lefthalf.filled")
                        .foregroundStyle(remote.isEmpty ? Color.secondary : Color.green)
                }
            }
            .popover(isPresented: $showsRemote, arrowEdge: .bottom) { RemoteContentPopover(message: message) }
            .help("What Pli blocked in this message")

            Spacer(minLength: Space.m)

            if let translation = DemoContent.translations[message.id] {
                let isTranslated = model.translatedMessageIDs.contains(message.id)
                Button { model.perform(.translate) } label: {
                    Label(isTranslated ? String(localized: "Show Original") : String(localized: "Translate to \(translation.language)"),
                          systemImage: "translate")
                }
            }
            if message.hasUnsubscribe, model.canModify {
                Button { showsUnsubscribe.toggle() } label: {
                    Label(unsubscribed ? String(localized: "Unsubscribed") : String(localized: "Unsubscribe"),
                          systemImage: unsubscribed ? "checkmark" : "bell.slash")
                }
                .disabled(unsubscribed)
                .popover(isPresented: $showsUnsubscribe, arrowEdge: .bottom) {
                    UnsubscribePopover(sender: message.sender.name) {
                        showsUnsubscribe = false
                        withAnimation(.snappy) { unsubscribed = true }
                    }
                }
            }
        }
        .buttonStyle(QuietButtonStyle(padding: EdgeInsets(top: 4, leading: 7, bottom: 4, trailing: 7)))
        .labelStyle(CompactLabelStyle())
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.xs)
        .frame(height: 34)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 11, weight: .semibold))
            configuration.title
        }
    }
}

private struct RemoteContentPopover: View {
    let message: Message

    var body: some View {
        let remote = message.remoteResources
        VStack(alignment: .leading, spacing: Space.m) {
            Label {
                Text(remote.isEmpty ? "No remote content" : "Remote content blocked")
                    .font(.system(size: 13, weight: .semibold))
            } icon: {
                Image(systemName: "shield.lefthalf.filled").foregroundStyle(remote.isEmpty ? Color.secondary : Color.green)
            }
            Text(remote.isEmpty
                ? "This message doesn't load anything from the internet."
                : "Pli blocks every internet request a message makes before it loads, so senders can't tell when you open it. Images that look like trackers are marked; that part is a heuristic.")
                .font(Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !remote.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(remote, id: \.url) { resource in
                        HStack(spacing: Space.s) {
                            Image(systemName: "nosign").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                            Text(resource.url.host() ?? resource.url.absoluteString)
                                .font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: Space.s)
                            if resource.isLikelyTracker {
                                Text("Likely tracker")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .padding(Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.quietFill, in: .rect(cornerRadius: Radius.control, style: .continuous))
            }
        }
        .padding(Space.l + 2)
        .frame(width: 320)
    }
}

private struct UnsubscribePopover: View {
    let sender: String
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Unsubscribe from \(sender)?").font(.system(size: 13, weight: .semibold))
            Text("\(Branding.name) sends the one-click request the sender provides. Past messages stay where they are.")
                .font(Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                DemoBadge(text: "Nothing is sent in the demo")
                Spacer()
                Button("Unsubscribe", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(Space.l + 2)
        .frame(width: 300)
    }
}

// MARK: - Body

private struct MessageBodyView: View {
    let message: Message
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var htmlHeight: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if model.translatedMessageIDs.contains(message.id), let translation = DemoContent.translations[message.id] {
                TranslationBanner(from: languageName(message.language), to: translation.language)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                RichText(markdown: translation.text)
            } else {
                switch message.body {
                case .text(let text):
                    RichText(markdown: text)
                case .html(let html):
                    // Senders design for a light page: keep their appearance on a sheet in dark mode.
                    HTMLBodyView(html: html, height: $htmlHeight)
                        .frame(height: htmlHeight)
                        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                        .overlay {
                            if colorScheme == .dark {
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.hairline)
                            }
                        }
                }
            }
        }
    }

    private func languageName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code
    }
}

private struct RichText: View {
    let markdown: String

    var body: some View {
        Text(attributed)
            .font(Typography.readerBody)
            .lineSpacing(5)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading)
    }

    private var attributed: AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
    }
}

private struct TranslationBanner: View {
    let from: String
    let to: String

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "translate").foregroundStyle(.blue)
            Text("Translated from \(from) to \(to)")
            Spacer()
            DemoBadge(text: "Demo translation")
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.leading, Space.m + 2)
        .padding(.trailing, Space.s)
        .frame(height: 32)
        .background(Color.blue.opacity(0.07), in: .rect(cornerRadius: Radius.control + 1, style: .continuous))
    }
}

// MARK: - Attachments

private struct AttachmentSection: View {
    let attachments: [Attachment]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m + 2) {
            HStack(spacing: Space.s) {
                Text("Attachments").font(.system(size: 12.5, weight: .semibold))
                Text("\(attachments.count) · \(attachments.reduce(0) { $0 + $1.byteCount }.formattedBytes)")
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: Space.m + 2)], alignment: .leading,
                spacing: Space.m + 2
            ) {
                ForEach(attachments) { AttachmentTile(attachment: $0) }
            }
        }
        .padding(.top, Space.l)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}

struct AttachmentTile: View {
    let attachment: Attachment
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        HStack(spacing: Space.l - 1) {
            Image(nsImage: NSWorkspace.shared.icon(for: attachment.fileType))
                .resizable()
                .frame(width: 36, height: 36)
                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(attachment.fileType.localizedDescription ?? "") · \(attachment.byteCount.formattedBytes)")
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.m + 2)
        .frame(height: 58)
        .background(Surface.raised, in: shape)
        .overlay(shape.strokeBorder(hovering ? Color.accentColor.opacity(0.35) : Color.hairline, lineWidth: hovering ? 1 : 0.5))
        .shadow(color: .black.opacity(hovering ? 0.08 : 0.03), radius: hovering ? 6 : 2, y: hovering ? 2 : 1)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
        .help("Quick Look and Save arrive with real mail")
        .accessibilityElement(children: .combine)
    }
}

extension Attachment {
    /// The extension is the most reliable hint; the declared type is the fallback.
    var fileType: UTType {
        UTType(filenameExtension: (name as NSString).pathExtension) ?? UTType(contentType) ?? .data
    }
}

// MARK: - Reply

private struct ReplyBar: View {
    let message: Message
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if model.showsReplySuggestions, let suggestions = DemoContent.replySuggestions[message.id] {
                HStack(spacing: Space.s) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            model.compose(ComposeSeed(kind: .reply, messageID: message.id, body: suggestion))
                        } label: {
                            Text(suggestion).lineLimit(1)
                        }
                        .buttonStyle(.pill)
                    }
                    DemoBadge()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: Space.s) {
                GlassEffectContainer(spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        Button { model.perform(.reply) } label: {
                            Label("Reply", systemImage: "arrowshape.turn.up.left")
                        }
                        .buttonStyle(.glassProminent)
                        Button { model.perform(.replyAll) } label: {
                            Label("Reply All", systemImage: "arrowshape.turn.up.left.2")
                        }
                        .buttonStyle(.glass)
                        Button { model.perform(.forward) } label: {
                            Label("Forward", systemImage: "arrowshape.turn.up.right")
                        }
                        .buttonStyle(.glass)
                    }
                }
                Spacer()
                if DemoContent.replySuggestions[message.id] != nil {
                    Button {
                        withAnimation(.snappy) { model.showsReplySuggestions.toggle() }
                    } label: {
                        Label("Suggested Replies", systemImage: "sparkles")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .labelStyle(CompactLabelStyle())
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.m + 2)
        .background(Surface.reader)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}

// MARK: - Toolbar

private struct ReaderToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItemGroup {
            commandButton(.archive)
            commandButton(.junk)
            commandButton(.delete)
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            Menu {
                ForEach([Mailbox.inbox, .archive, .junk, .trash], id: \.self) { mailbox in
                    Button(mailbox.title, systemImage: mailbox.symbol) {
                        if let id = model.selectedMessageID { model.move(id, to: mailbox) }
                    }
                }
            } label: {
                Label("Move", systemImage: "folder")
            }
            .menuIndicator(.hidden)
            .help("Move To")
            .disabled(model.selectedMessage == nil || !model.canModify)
            Menu {
                ForEach(model.labels, id: \.self) { label in
                    Toggle(label, isOn: Binding(
                        get: { model.selectedMessage?.labels.contains(label) == true },
                        set: { _ in if let id = model.selectedMessageID { model.toggleLabel(label, on: id) } }))
                }
            } label: {
                Label("Label", systemImage: "tag")
            }
            .menuIndicator(.hidden)
            .help("Label")
            .disabled(model.selectedMessage == nil || !model.canModify)
            Menu {
                Button("Later Today", systemImage: "clock") { snooze() }
                Button("Tomorrow", systemImage: "sunrise") { snooze() }
                Button("This Weekend", systemImage: "sofa") { snooze() }
                Button("Next Week", systemImage: "calendar") { snooze() }
            } label: {
                Label("Snooze", systemImage: "alarm")
            }
            .menuIndicator(.hidden)
            .help("Snooze")
            .disabled(model.selectedMessage == nil || !model.canModify)
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            commandButton(.summarize)
            commandButton(.toggleUnread)
            commandButton(.toggleFlag)
        }
        ToolbarSpacer(.flexible)
        ToolbarItem {
            Button { model.perform(.assistant) } label: {
                Label("Pli Intelligence", systemImage: "sparkles")
            }
            .help("Pli Intelligence (⌘J)")
        }
    }

    private func commandButton(_ command: AppCommand) -> some View {
        Button { model.perform(command) } label: {
            Label(model.title(for: command), systemImage: command == .toggleFlag && model.selectedMessage?.isFlagged == true
                ? "flag.fill" : command.symbol)
        }
        .help(command.shortcutLabel.map { "\(model.title(for: command)) (\($0))" } ?? model.title(for: command))
        .disabled(!model.canPerform(command))
    }

    private func snooze() {
        if let id = model.selectedMessageID { model.move(id, to: .snoozed) }
    }
}
