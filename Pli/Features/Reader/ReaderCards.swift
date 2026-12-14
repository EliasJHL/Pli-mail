import MailEngine
import SwiftUI

/// A summary that waits to be asked for, then streams in and can fold away.
struct SummaryCard: View {
    let message: Message
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.summaryStates[message.id]
        VStack(alignment: .leading, spacing: 0) {
            Button {
                switch state {
                case .ready: model.collapseSummary(message)
                case .generating: break
                default: model.expandSummary(message)
                }
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .symbolEffect(.pulse, isActive: isGenerating(state))
                    Text("Summary").font(.system(size: 12.5, weight: .semibold))
                    Text(headerDetail(state))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: Space.s)
                    DemoBadge()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen(state) ? 180 : 0))
                }
                .padding(.horizontal, Space.l)
                .frame(height: 36)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(isOpen(state) ? "Collapse summary" : "Summarize this message"))

            switch state {
            case .generating(let partial):
                Text(partial.isEmpty ? " " : partial)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            case .ready(let summary):
                SummaryContent(summary: summary)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.l)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            default:
                EmptyView()
            }
        }
        .background(Color.accentColor.opacity(0.055), in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.16), lineWidth: 0.75))
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
    }

    private func isOpen(_ state: AppModel.SummaryState?) -> Bool {
        switch state {
        case .generating, .ready: true
        default: false
        }
    }

    private func isGenerating(_ state: AppModel.SummaryState?) -> Bool {
        if case .generating = state { return true }
        return false
    }

    private func headerDetail(_ state: AppModel.SummaryState?) -> String {
        switch state {
        case .generating: String(localized: "Writing…")
        case .ready: String(localized: "· simulated")
        case .collapsed(let summary?): "· " + summary.gist
        default: String(localized: "· Click to summarize")
        }
    }
}

private struct SummaryContent: View {
    let summary: DemoContent.Summary
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m + 2) {
            Text(summary.gist)
                .font(.system(size: 13.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(summary.points, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Circle().fill(Color.accentColor.opacity(0.6)).frame(width: 4, height: 4).offset(y: -2)
                        Text(point).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !summary.dates.isEmpty {
                HStack(spacing: Space.s) {
                    ForEach(summary.dates, id: \.self) { date in
                        Label(date, systemImage: "calendar")
                            .labelStyle(CompactLabelStyle())
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(Color.orange.opacity(0.1), in: .rect(cornerRadius: 6, style: .continuous))
                    }
                }
            }
            HStack(spacing: Space.xs) {
                Text("Simulated for the visual review. No model was used.")
                    .font(Typography.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    Clipboard.copy(([summary.gist] + summary.points.map { "• \($0)" }).joined(separator: "\n"))
                    withAnimation(.snappy) { copied = true }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.quiet)
                .labelStyle(CompactLabelStyle())
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
            }
        }
    }
}

/// The sign-in code, one tile per character, with a copy button that confirms itself.
struct CodeCard: View {
    let message: Message
    let code: VerificationCode
    @Environment(AppModel.self) private var model

    var body: some View {
        let copied = model.copiedCodeMessageID == message.id
        let characters = Array(code.value)
        let split = characters.count == 6 || characters.count == 8 ? characters.count / 2 : characters.count
        HStack(alignment: .center, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.m) {
                Label("Sign-in code", systemImage: "key.fill")
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.teal)
                HStack(spacing: 5) {
                    ForEach(Array(characters.enumerated()), id: \.offset) { index, character in
                        Text(String(character))
                            .font(Typography.code)
                            .frame(width: 30, height: 40)
                            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
                            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
                            .padding(.leading, index == split && split < characters.count ? Space.s : 0)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(Text("Code \(code.value.map(String.init).joined(separator: " "))"))
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: Space.s) {
                Button { model.copyCode(for: message) } label: {
                    Label(copied ? "Copied" : "Copy Code", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minWidth: 96)
                }
                .buttonStyle(.glassProminent)
                .tint(copied ? .green : .accentColor)
                Text(copied ? "Copied · marked private for clipboard managers" : "⇧⌘C")
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
        }
        .padding(Space.l + 2)
        .background(Color.teal.opacity(0.06), in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.teal.opacity(0.2), lineWidth: 0.75))
        .animation(.snappy, value: copied)
    }
}
