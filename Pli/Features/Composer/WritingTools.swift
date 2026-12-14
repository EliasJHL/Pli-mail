import MailEngine
import SwiftUI

enum WritingTool: Hashable {
    case proofread, rewrite, shorten, expand
    case tone(RewriteTone)
    case translate(String)

    static let languages = ["Français", "Español", "Deutsch"]

    var title: String {
        switch self {
        case .proofread: String(localized: "Proofread")
        case .rewrite: String(localized: "Rewrite")
        case .shorten: String(localized: "Shorten")
        case .expand: String(localized: "Expand")
        case .tone(let tone): String(localized: "Tone: \(tone.title)")
        case .translate(let language): String(localized: "Translate to \(language)")
        }
    }

    var symbol: String {
        switch self {
        case .proofread: "checkmark.circle"
        case .rewrite: "arrow.triangle.2.circlepath"
        case .shorten: "text.badge.minus"
        case .expand: "text.badge.plus"
        case .tone: "theatermasks"
        case .translate: "translate"
        }
    }

    var tint: Color {
        switch self {
        case .proofread: .green
        case .rewrite: .blue
        case .shorten: .orange
        case .expand: .teal
        case .tone: .purple
        case .translate: .indigo
        }
    }

    func task(for text: String) -> AITask {
        switch self {
        case .proofread: .proofread(text)
        case .rewrite: .rewrite(text, tone: nil)
        case .shorten: .shorten(text)
        case .expand: .expand(text)
        case .tone(let tone): .rewrite(text, tone: tone)
        case .translate(let language): .translate(text, toLanguage: language)
        }
    }
}

/// A proposed change lives beside the draft; the draft is untouched until Apply.
enum WritingProposal: Equatable {
    case idle
    case generating(WritingTool, partial: String)
    case ready(WritingTool, original: String, proposal: String, range: NSRange)
    case unavailable(WritingTool, reason: String)
    case applied(WritingTool)

    var isActive: Bool {
        switch self {
        case .idle, .applied: false
        default: true
        }
    }
}

struct WritingToolsMenu: View {
    let scopeIsSelection: Bool
    let wordCount: Int
    let run: (WritingTool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Writing Tools").font(.system(size: 13, weight: .semibold))
                    Text(scopeIsSelection ? "Applies to the selection · \(wordCount) words" : "Applies to the whole message")
                        .font(Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                DemoBadge()
            }
            .padding(.horizontal, Space.s)
            .padding(.bottom, Space.s)

            item(.proofread, detail: "Spelling and grammar")
            item(.rewrite, detail: "Clearer, same tone")
            item(.shorten, detail: "Keep only what matters")
            item(.expand, detail: "Add useful detail")

            group("Tone") {
                ForEach(RewriteTone.allCases, id: \.self) { tone in
                    chip(tone.title) { run(.tone(tone)) }
                }
            }
            group("Translate") {
                ForEach(WritingTool.languages, id: \.self) { language in
                    chip(language) { run(.translate(language)) }
                }
            }

            Divider().padding(.vertical, Space.xs)
            Label("Simulated results. Nothing leaves this Mac in this build.", systemImage: "info.circle")
                .labelStyle(CompactLabelStyle())
                .font(Typography.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, Space.s)
        }
        .padding(Space.m + 2)
        .frame(width: 290)
    }

    private func item(_ tool: WritingTool, detail: LocalizedStringKey) -> some View {
        Button { run(tool) } label: {
            HStack(spacing: Space.m + 2) {
                ToolGlyph(tool: tool)
                VStack(alignment: .leading, spacing: 0) {
                    Text(tool.title).font(.system(size: 13))
                    Text(detail).font(Typography.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(QuietButtonStyle(padding: EdgeInsets(top: 5, leading: 6, bottom: 5, trailing: 6)))
    }

    private func group<Content: View>(_ title: LocalizedStringKey, @ViewBuilder chips: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(Typography.captionStrong).foregroundStyle(.secondary)
            HStack(spacing: Space.s) { chips() }
        }
        .padding(.horizontal, Space.s)
        .padding(.top, Space.m)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.pill)
    }
}

/// A small tinted square behind each tool's symbol.
struct ToolGlyph: View {
    let tool: WritingTool

    var body: some View {
        Image(systemName: tool.symbol)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(tool.tint)
            .frame(width: 24, height: 24)
            .background(tool.tint.opacity(0.13), in: .rect(cornerRadius: 6, style: .continuous))
    }
}

/// The proposed change, with the words it changes highlighted. Apply replaces; Cancel discards.
struct ProposalPanel: View {
    let state: WritingProposal
    let cancel: () -> Void
    let apply: () -> Void
    let undo: () -> Void

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .applied(let tool):
            HStack(spacing: Space.s) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("\(tool.title) applied").fontWeight(.medium)
                Spacer()
                Button("Undo", action: undo).buttonStyle(.quiet).foregroundStyle(Color.accentColor)
                Button { cancel() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.quiet)
                    .accessibilityLabel(Text("Dismiss"))
            }
            .font(.system(size: 12.5))
            .padding(.leading, Space.l + 2)
            .padding(.trailing, Space.s)
            .frame(height: 40)
            .floatingPanel(cornerRadius: 12)
        default:
            panel
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.m) {
                if let tool { ToolGlyph(tool: tool) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(tool?.title ?? "").font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(Typography.caption).foregroundStyle(.secondary)
                }
                Spacer()
                DemoBadge()
            }
            .padding(Space.l)

            Divider().opacity(0.6)

            ScrollView {
                Group {
                    switch state {
                    case .generating(_, let partial):
                        Text(partial.isEmpty ? String(localized: "Writing…") : partial)
                            .foregroundStyle(partial.isEmpty ? .secondary : .primary)
                    case .ready(_, let original, let proposal, _):
                        Text(highlighted(proposal, against: original))
                    case .unavailable(_, let reason):
                        Label(reason, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    default:
                        EmptyView()
                    }
                }
                .font(.system(size: 13.5))
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.l)
            }
            .frame(maxHeight: 220)

            Divider().opacity(0.6)

            HStack(spacing: Space.s) {
                if case .generating = state {
                    ProgressView().controlSize(.small)
                    Text("Writing…").font(Typography.caption).foregroundStyle(.secondary)
                } else if case .ready = state {
                    Text("Highlighted words change. Your draft stays as it is until you apply.")
                        .font(Typography.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Apply", action: apply)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isReady)
            }
            .controlSize(.regular)
            .padding(Space.m + 2)
        }
        .floatingPanel(cornerRadius: 14)
    }

    private var tool: WritingTool? {
        switch state {
        case .generating(let tool, _), .ready(let tool, _, _, _), .unavailable(let tool, _): tool
        default: nil
        }
    }

    private var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    private var subtitle: String {
        switch state {
        case .generating: String(localized: "Preparing a proposal")
        case .ready(_, _, _, let range): range.location == 0 ? String(localized: "Proposal") : String(localized: "Proposal for the selection")
        case .unavailable: String(localized: "Unavailable")
        default: ""
        }
    }

    private func highlighted(_ proposal: String, against original: String) -> AttributedString {
        var result = AttributedString(proposal)
        for range in WordDiff.changedRanges(from: original, to: proposal) {
            guard let lower = AttributedString.Index(range.lowerBound, within: result),
                let upper = AttributedString.Index(range.upperBound, within: result)
            else { continue }
            result[lower..<upper].backgroundColor = Color.accentColor.opacity(0.18)
            result[lower..<upper].foregroundColor = Color.primary
        }
        return result
    }
}
