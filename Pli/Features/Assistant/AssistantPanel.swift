import MailEngine
import SwiftUI

enum IntelligenceAction: Hashable {
    case summarize, important, draftReply, actionItems, translate
    case question(String)

    static let suggestions: [IntelligenceAction] = [.summarize, .important, .draftReply, .actionItems, .translate]

    var title: String {
        switch self {
        case .summarize: String(localized: "Summarize this conversation")
        case .important: String(localized: "Identify important emails")
        case .draftReply: String(localized: "Draft a reply")
        case .actionItems: String(localized: "Extract action items and deadlines")
        case .translate: String(localized: "Translate this message")
        case .question(let text): text
        }
    }

    var symbol: String {
        switch self {
        case .summarize: "text.line.3.summary"
        case .important: "exclamationmark.circle"
        case .draftReply: "arrowshape.turn.up.left"
        case .actionItems: "checklist"
        case .translate: "translate"
        case .question: "text.bubble"
        }
    }

    var tint: Color {
        switch self {
        case .summarize: .indigo
        case .important: .orange
        case .draftReply: .blue
        case .actionItems: .green
        case .translate: .teal
        case .question: .secondary
        }
    }

    /// Actions about one message need one selected.
    var needsMessage: Bool {
        switch self {
        case .important, .question: false
        default: true
        }
    }
}

/// The conversation lives in the model so it survives closing the panel.
@Observable
final class AssistantConversation {
    struct Turn: Identifiable, Equatable {
        enum Status: Equatable { case thinking, streaming, done, stopped, unavailable(String) }
        let id = UUID()
        let action: IntelligenceAction
        let subject: String?
        var text = ""
        var status = Status.thinking
        var draftFor: Message.ID?
    }

    var turns: [Turn] = []
    var draft = ""
    private var task: Task<Void, Never>?

    var isBusy: Bool {
        guard let last = turns.last else { return false }
        return last.status == .thinking || last.status == .streaming
    }

    func run(_ action: IntelligenceAction, message: Message?, inbox: [Message], ai: AIService) {
        guard !isBusy else { return }
        if case .question = action { draft = "" }
        let context = message.map(MessageContext.init)
        let task: AITask
        switch action {
        case .summarize: task = .summarize(context ?? .empty)
        case .important: task = .importantMessages(inbox.map(MessageContext.init))
        case .draftReply: task = .draftReply(context ?? .empty)
        case .actionItems: task = .actionItems(context ?? .empty)
        case .translate: task = .translateMessage(context ?? .empty, toLanguage: Locale.current.localizedString(forLanguageCode: "en") ?? "English")
        case .question(let text): task = .ask(text, context: inbox.map(MessageContext.init))
        }
        withAnimation(.snappy) {
            turns.append(Turn(action: action, subject: action.needsMessage ? message?.subject : nil,
                              draftFor: action == .draftReply ? message?.id : nil))
        }
        let index = turns.count - 1
        self.task = Task {
            do {
                for try await partial in ai.respond(to: task) {
                    turns[index].text = partial
                    turns[index].status = .streaming
                }
                turns[index].status = .done
            } catch is CancellationError {
                turns[index].status = .stopped
            } catch {
                turns[index].status = .unavailable(error.localizedDescription)
            }
        }
    }

    func stop() {
        task?.cancel()
        if let last = turns.indices.last, isBusy { turns[last].status = .stopped }
    }

    func clear() {
        stop()
        withAnimation(.snappy) { turns.removeAll() }
    }
}

extension MessageContext {
    static let empty = MessageContext(Message(
        id: "", accountID: "", sender: Contact(name: "", address: ""), recipients: [], subject: "", body: .text(""), date: .now))
}

/// Pli Intelligence: contextual actions first, a question field always within reach.
struct AssistantPanel: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    @State private var contentHeight: CGFloat = 0

    private var conversation: AssistantConversation { model.assistant }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.separatorSoft).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        if conversation.turns.isEmpty { actions } else { transcript }
                    }
                    .padding(Space.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: conversation.turns.last?.text) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .frame(height: min(max(contentHeight, 60), 380))
            input
        }
        .frame(width: 380)
        .floatingPanel()
        .onExitCommand { withAnimation(.snappy) { model.isAssistantOpen = false } }
    }

    private var header: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text("Pli Intelligence").font(.system(size: 13, weight: .semibold))
            Spacer()
            ModelAvailability()
            if !conversation.turns.isEmpty {
                Button { conversation.clear() } label: { Image(systemName: "square.and.pencil") }
                    .help("New Conversation")
            }
            Button { withAnimation(.snappy) { model.isAssistantOpen = false } } label: { Image(systemName: "xmark") }
                .help("Close (esc)")
        }
        .buttonStyle(.quiet)
        .font(.system(size: 11, weight: .semibold))
        .padding(.leading, Space.l + 2)
        .padding(.trailing, Space.s)
        .frame(height: 42)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let message = model.selectedMessage {
                Label(message.subject, systemImage: "envelope")
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, Space.s)
                    .padding(.bottom, Space.s)
            }
            ForEach(IntelligenceAction.suggestions, id: \.self) { action in
                let enabled = !action.needsMessage || model.selectedMessage != nil
                Button { run(action) } label: {
                    HStack(spacing: Space.m + 2) {
                        Image(systemName: action.symbol)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(action.tint)
                            .frame(width: 24, height: 24)
                            .background(action.tint.opacity(0.13), in: .rect(cornerRadius: 6, style: .continuous))
                        Text(action.title).font(.system(size: 13))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(QuietButtonStyle(padding: EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)))
                .disabled(!enabled)
                .help(enabled ? action.title : String(localized: "Select a message first"))
            }
        }
    }

    private var transcript: some View {
        ForEach(conversation.turns) { turn in
            TurnView(turn: turn, retry: { run(turn.action) })
        }
    }

    private var input: some View {
        @Bindable var conversation = conversation
        return HStack(spacing: Space.s) {
            TextField("Ask about your mail…", text: $conversation.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit { ask() }
            Button {
                if conversation.isBusy { conversation.stop() } else { ask() }
            } label: {
                Image(systemName: conversation.isBusy ? "stop.fill" : "arrow.up")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(
                        conversation.draft.isEmpty && !conversation.isBusy ? Color.secondary.opacity(0.4) : Color.accentColor,
                        in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(conversation.draft.isEmpty && !conversation.isBusy)
            .accessibilityLabel(Text(conversation.isBusy ? "Stop" : "Ask"))
            .help(conversation.isBusy ? "Stop" : "Ask")
        }
        .padding(.leading, Space.l + 2)
        .padding(.trailing, Space.m)
        .padding(.vertical, Space.m + 1)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
    }

    private func run(_ action: IntelligenceAction) {
        let inbox = model.messages.filter { $0.mailbox == .inbox }
        conversation.run(action, message: model.selectedMessage, inbox: inbox, ai: model.ai)
    }

    private func ask() {
        let question = conversation.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        run(.question(question))
    }
}

private struct TurnView: View {
    let turn: AssistantConversation.Turn
    let retry: () -> Void
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s + 1) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: turn.action.symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(turn.action.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(turn.action.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                    if let subject = turn.subject {
                        Text(subject).font(Typography.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }

            switch turn.status {
            case .thinking:
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.mini)
                    Text("Working…").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
            case .unavailable(let reason):
                Label(reason, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.quietFill, in: .rect(cornerRadius: Radius.control + 1, style: .continuous))
            default:
                Text(attributed)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            footer
        }
        .padding(.bottom, Space.xs)
    }

    @ViewBuilder private var footer: some View {
        switch turn.status {
        case .done, .stopped:
            HStack(spacing: 2) {
                if turn.status == .stopped {
                    Text("Stopped").font(Typography.caption).foregroundStyle(.orange)
                } else {
                    DemoBadge(text: "Demo response")
                }
                Spacer()
                if let id = turn.draftFor, turn.status == .done {
                    Button("Open in Composer") {
                        model.compose(ComposeSeed(kind: .reply, messageID: id, body: turn.text))
                    }
                }
                Button {
                    Clipboard.copy(turn.text)
                    withAnimation(.snappy) { copied = true }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                }
                .help("Copy")
                .disabled(turn.text.isEmpty)
                Button(action: retry) { Image(systemName: "arrow.clockwise") }
                    .help("Retry")
            }
            .buttonStyle(.quiet)
            .font(.system(size: 11.5, weight: .medium))
        case .unavailable:
            HStack {
                Spacer()
                Button("Retry", action: retry).buttonStyle(.quiet).font(.system(size: 11.5, weight: .medium))
            }
        default:
            EmptyView()
        }
    }

    private var attributed: AttributedString {
        (try? AttributedString(markdown: turn.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(turn.text)
    }
}

/// A dot and a word: what answers right now. Details on hover, never a claim the model can't back.
struct ModelAvailability: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let installed = model.ai.modelState != .notInstalled && model.ai.modelState != .incomplete
        HStack(spacing: 5) {
            Circle().fill(installed ? Color.green : Color.orange).frame(width: 6, height: 6)
            Text(installed ? "Local model" : "Demo").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(Color.quietFill, in: Capsule())
        .help(installed
            ? "\(model.ai.model.displayName) is installed."
            : "No local model is installed. Responses are simulated for review; \(model.ai.model.displayName) is planned.")
        .accessibilityElement(children: .combine)
    }
}
