import MailEngine
import SwiftUI
import UniformTypeIdentifiers

struct ComposerView: View {
    let seed: ComposeSeed
    @Environment(AppModel.self) private var model

    @State private var fromID: Account.ID = ""
    @State private var to: [Contact] = []
    @State private var cc: [Contact] = []
    @State private var showsCc = false
    @State private var subject = ""
    @State private var text = ""
    @State private var attachments: [Attachment] = []
    @State private var showsFormatting = true
    @State private var showsWritingTools = false
    @State private var importing = false
    @State private var proposal: WritingProposal = .idle
    @State private var proposalTask: Task<Void, Never>?
    @State private var sendNotice = false
    @State private var prepared = false
    @State private var editor = EditorController()

    private var replyTo: Message? { model.message(seed.messageID) }

    var body: some View {
        VStack(spacing: 0) {
            if let replyTo, seed.kind != .new { ReplyContext(message: replyTo, kind: seed.kind) }
            fields
            if !attachments.isEmpty { attachmentChips }
            if showsFormatting {
                FormattingBar(editor: editor, openWritingTools: { showsWritingTools = true })
                    .transition(.opacity)
            }
            RichTextEditor(text: $text, controller: editor)
                .frame(minHeight: 200)
            if let suggestions, proposal == .idle {
                SuggestionRow(suggestions: suggestions) { suggestion in
                    text = suggestion
                    editor.focus()
                }
            }
        }
        .background(Surface.reader)
        .overlay(alignment: .bottom) {
            ProposalPanel(state: proposal, cancel: cancelProposal, apply: applyProposal, undo: undoApplied)
                .padding(Space.l)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .animation(.snappy(duration: 0.25), value: proposal)
        .frame(minWidth: 580, minHeight: 480)
        .navigationTitle(subject.isEmpty ? String(localized: "New Message") : subject)
        .toolbar { toolbar }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true, onCompletion: attach)
        .overlay(alignment: .top) {
            if sendNotice {
                Label(model.isDemo ? "Not sent — sending is disabled in the demo" : "Not sent — \(Branding.name) is read-only for now",
                      systemImage: model.isDemo ? "flask" : "lock")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, Space.l)
                    .frame(height: 30)
                    .floatingPanel(cornerRadius: 15)
                    .padding(.top, Space.m)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear(perform: prepare)
        #if DEBUG
            .onChange(of: model.reviewWritingRequest) {
                if let tool = model.reviewWritingRequest { run(tool) }
            }
            .onChange(of: model.reviewApplyProposal) { applyProposal() }
        #endif
    }

    // MARK: Fields

    private var fields: some View {
        VStack(spacing: 0) {
            FieldRow(title: "From") {
                Menu {
                    ForEach(model.accounts) { account in
                        Button { fromID = account.id } label: { Text("\(account.name) — \(account.address)") }
                    }
                } label: {
                    if let account = model.account(fromID) {
                        HStack(spacing: Space.s) {
                            AccountTile(account: account, size: 16, showsProvider: false)
                            Text(DemoMailbox.me.name).font(.system(size: 13, weight: .medium))
                            Text(account.address).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.quiet)
                .fixedSize()
                Spacer()
            }
            FieldRow(title: "To") {
                RecipientField(recipients: $to)
                if !showsCc {
                    Button("Cc") { withAnimation(.snappy) { showsCc = true } }
                        .buttonStyle(.quiet)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if showsCc {
                FieldRow(title: "Cc") { RecipientField(recipients: $cc) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            FieldRow(title: "Subject") {
                TextField("Subject", text: $subject)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
            }
        }
    }

    private var attachmentChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
                ForEach(attachments) { attachment in
                    HStack(spacing: Space.s) {
                        Image(nsImage: NSWorkspace.shared.icon(for: attachment.fileType))
                            .resizable().frame(width: 18, height: 18)
                        Text(attachment.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text(attachment.byteCount.formattedBytes).font(Typography.caption).foregroundStyle(.secondary)
                        Button {
                            withAnimation(.snappy) { attachments.removeAll { $0.id == attachment.id } }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.quiet)
                        .accessibilityLabel(Text("Remove \(attachment.name)"))
                    }
                    .padding(.leading, Space.m)
                    .frame(height: 28)
                    .background(Color.quietFill, in: .rect(cornerRadius: Radius.control, style: .continuous))
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button(action: send) {
                Label("Send", systemImage: "paperplane.fill")
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(to.isEmpty)
            .help("Send (⌘↩)")
        }
        ToolbarItemGroup {
            Button { importing = true } label: { Label("Attach", systemImage: "paperclip") }
                .help("Attach Files")
            Button { withAnimation(.snappy) { showsFormatting.toggle() } } label: {
                Label("Format", systemImage: "textformat")
            }
            .help(showsFormatting ? "Hide Formatting" : "Show Formatting")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button { showsWritingTools.toggle() } label: {
                Label("Writing Tools", systemImage: "wand.and.sparkles")
            }
            .help("Writing Tools")
            .popover(isPresented: $showsWritingTools, arrowEdge: .bottom) {
                WritingToolsMenu(
                    scopeIsSelection: editor.selectedRange.length > 0,
                    wordCount: editor.selectedText.split(whereSeparator: \.isWhitespace).count
                ) { tool in
                    showsWritingTools = false
                    run(tool)
                }
            }
        }
    }

    // MARK: Behaviour

    private var suggestions: [String]? {
        guard seed.kind == .reply, let id = seed.messageID else { return nil }
        return DemoContent.replySuggestions[id]
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        fromID = replyTo?.accountID ?? model.selectedAccountID ?? model.accounts[1].id
        switch seed.kind {
        case .new:
            break
        case .reply, .replyAll:
            if let replyTo {
                to = [replyTo.sender]
                if seed.kind == .replyAll {
                    cc = replyTo.recipients.filter { $0.address != DemoMailbox.me.address }
                    showsCc = !cc.isEmpty
                }
                subject = replyTo.subject.hasPrefix("Re:") ? replyTo.subject : "Re: \(replyTo.subject)"
                text = seed.body ?? (replyTo.id == "maya-launch" ? DemoContent.draftWithTypos : "")
            }
        case .forward:
            if let replyTo {
                subject = "Fwd: \(replyTo.subject)"
                attachments = replyTo.attachments
            }
        }
    }

    /// Works on the selection when there is one, otherwise on the whole draft. The draft is not touched.
    private func run(_ tool: WritingTool) {
        let selection = editor.selectedRange
        let range = selection.length > 0 ? selection : NSRange(location: 0, length: (text as NSString).length)
        let original = (text as NSString).substring(with: range)
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        proposalTask?.cancel()
        proposal = .generating(tool, partial: "")
        proposalTask = Task {
            var result = ""
            do {
                for try await partial in model.ai.respond(to: tool.task(for: original)) {
                    result = partial
                    proposal = .generating(tool, partial: partial)
                }
                proposal = .ready(tool, original: original, proposal: result, range: range)
            } catch is CancellationError {
                proposal = .idle
            } catch {
                proposal = .unavailable(tool, reason: error.localizedDescription)
            }
        }
    }

    private func applyProposal() {
        guard case .ready(let tool, _, let result, let range) = proposal else { return }
        editor.replace(range, with: result)  // one undoable edit in the text view
        proposal = .applied(tool)
    }

    private func cancelProposal() {
        proposalTask?.cancel()
        proposal = .idle
    }

    private func undoApplied() {
        editor.undo()
        proposal = .idle
    }

    private func attach(_ result: Result<[URL], any Error>) {
        guard case .success(let urls) = result else { return }
        let added = urls.map { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
            return Attachment(
                name: url.lastPathComponent, byteCount: values?.fileSize ?? 0,
                contentType: values?.contentType?.identifier ?? UTType.data.identifier)
        }
        withAnimation(.snappy) { attachments.append(contentsOf: added) }
    }

    private func send() {
        withAnimation(.snappy) { sendNotice = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.snappy) { sendNotice = false }
        }
    }
}

// MARK: - Pieces

private struct FieldRow<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
            content
        }
        .padding(.horizontal, Space.xl)
        .frame(minHeight: 38)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1).padding(.leading, Space.xl) }
    }
}

private struct RecipientField: View {
    @Binding var recipients: [Contact]
    @State private var draft = ""

    var body: some View {
        FlowLayout {
            ForEach(recipients, id: \.address) { contact in
                RecipientToken(contact: contact) {
                    withAnimation(.snappy) { recipients.removeAll { $0.address == contact.address } }
                }
            }
            TextField(recipients.isEmpty ? "Name or address" : "", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .frame(minWidth: 120)
                .onSubmit(commit)
                .onKeyPress(.delete) {
                    guard draft.isEmpty, !recipients.isEmpty else { return .ignored }
                    recipients.removeLast()
                    return .handled
                }
        }
        .padding(.vertical, Space.s)
    }

    private func commit() {
        let address = draft.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else { return }
        let name = address.split(separator: "@").first.map(String.init)?.capitalized ?? address
        withAnimation(.snappy) { recipients.append(Contact(name: name, address: address)) }
        draft = ""
    }
}

private struct RecipientToken: View {
    let contact: Contact
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            SenderAvatar(contact: contact, size: 18)
            Text(contact.name).font(.system(size: 12.5, weight: .medium))
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Remove \(contact.name)"))
            }
        }
        .padding(.leading, 2)
        .padding(.trailing, 8)
        .frame(height: 22)
        .background(Color.accentColor.opacity(hovering ? 0.16 : 0.1), in: Capsule())
        .onHover { hovering = $0 }
        .help(contact.address)
    }
}

private struct ReplyContext: View {
    let message: Message
    let kind: ComposeSeed.Kind

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: kind == .forward ? "arrowshape.turn.up.right.fill" : "arrowshape.turn.up.left.fill")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(kind == .forward ? "Forwarding" : "Replying to")
                .foregroundStyle(.secondary)
            Text(message.sender.name).fontWeight(.medium)
            Text("· \(message.subject)").foregroundStyle(.secondary).lineLimit(1)
            Spacer()
        }
        .font(.system(size: 12))
        .padding(.horizontal, Space.xl)
        .frame(height: 30)
        .background(Surface.list)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}

/// Every control here works; the active state mirrors the selection.
private struct FormattingBar: View {
    let editor: EditorController
    let openWritingTools: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Menu {
                ForEach(ParagraphStyle.allCases, id: \.self) { style in
                    Button(style.title) { editor.apply(style) }
                }
            } label: {
                Text(editor.paragraphStyle.title)
                    .font(.system(size: 12, weight: .medium))
                    .frame(minWidth: 56, alignment: .leading)
            }
            .menuStyle(.button)
            .buttonStyle(.quiet)
            .fixedSize()
            .help("Paragraph Style")

            group {
                tool("bold", "Bold", isOn: editor.isBold) { editor.toggle(.bold) }
                tool("italic", "Italic", isOn: editor.isItalic) { editor.toggle(.italic) }
                tool("underline", "Underline", isOn: editor.isUnderlined) { editor.toggle(.underlineStyle) }
                tool("strikethrough", "Strikethrough", isOn: editor.isStruck) { editor.toggle(.strikethroughStyle) }
            }
            group {
                tool("list.bullet", "Bulleted List", isOn: false) { editor.insertList(numbered: false) }
                tool("list.number", "Numbered List", isOn: false) { editor.insertList(numbered: true) }
            }
            tool("eraser", "Clear Formatting", isOn: false) { editor.clearFormatting() }

            Spacer()

            Button(action: openWritingTools) {
                Label("Writing Tools", systemImage: "wand.and.sparkles")
            }
            .buttonStyle(.pill)
            .labelStyle(CompactLabelStyle())
            .help("Proofread, rewrite, shorten, expand, change tone or translate")
        }
        .padding(.horizontal, Space.l)
        .frame(height: 40)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 1) { content() }
            .padding(2)
            .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: Radius.control + 1, style: .continuous))
    }

    private func tool(_ symbol: String, _ title: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: isOn ? .bold : .medium))
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
                .frame(width: 24, height: 22)
                .background(isOn ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: Radius.control - 1, style: .continuous))
        }
        .buttonStyle(QuietButtonStyle(padding: EdgeInsets()))
        .help(title)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SuggestionRow: View {
    let suggestions: [String]
    let pick: (String) -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Label("Suggestions", systemImage: "sparkles")
                .labelStyle(CompactLabelStyle())
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button { pick(suggestion) } label: { Text(suggestion).lineLimit(1) }
                            .buttonStyle(.pill)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
            }
            DemoBadge()
        }
        .padding(.horizontal, Space.xl)
        .frame(height: 44)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }
}
