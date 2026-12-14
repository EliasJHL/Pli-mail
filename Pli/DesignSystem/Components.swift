import AppKit
import MailEngine
import SwiftUI

// MARK: - Identity

/// An account's tile: its colour, a one-letter monogram and the provider underneath.
struct AccountTile: View {
    let account: Account
    var size: CGFloat = 28
    var isSelected = false
    var showsProvider = true
    var unreadCount = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        shape
            .fill(account.color.gradient)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
            .overlay {
                Text(account.monogram)
                    .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if showsProvider {
                    ProviderBadge(provider: account.provider, size: size * 0.44).offset(x: size * 0.15, y: size * 0.15)
                }
            }
            .overlay(alignment: .topTrailing) {
                if unreadCount > 0 { CountBadge(count: unreadCount).offset(x: size * 0.24, y: -size * 0.24) }
            }
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: size * 0.3 + 3.5, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .padding(-3.5)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("\(account.name), \(account.address)"))
    }
}

/// The provider glyph in a small disc, ringed with the window background so it detaches from the tile.
struct ProviderBadge: View {
    let provider: MailProvider
    var size: CGFloat = 13

    var body: some View {
        Circle()
            .fill(Color(nsColor: .windowBackgroundColor))
            .frame(width: size + 3, height: size + 3)
            .overlay {
                if let logo = provider.logo {
                    // The provider's own mark, on white so every logo keeps its colours in both appearances.
                    Circle().fill(.white).frame(width: size, height: size)
                        .overlay { Image(nsImage: logo).resizable().scaledToFit().frame(width: size * 0.64, height: size * 0.64) }
                        .overlay { Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5) }
                } else {
                    Circle().fill(provider.tint.gradient).frame(width: size, height: size)
                        .overlay {
                            Image(systemName: provider.symbol)
                                .font(.system(size: size * 0.52, weight: .bold))
                                .foregroundStyle(.white)
                        }
                }
            }
            .accessibilityHidden(true)
    }
}

/// A provider's logo at full size, for lists where the provider is the subject.
struct ProviderLogo: View {
    let provider: MailProvider
    var size: CGFloat = 24

    var body: some View {
        Group {
            if let logo = provider.logo {
                Image(nsImage: logo).resizable().scaledToFit().padding(size * 0.04)
            } else {
                ProviderBadge(provider: provider, size: size - 3)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// People get a soft round monogram; organisations a square glyph, so they can be told apart at a glance.
struct SenderAvatar: View {
    let contact: Contact
    var size: CGFloat = 32
    /// In unified views, the receiving account rides on the avatar's corner.
    var account: Account?

    private static let hues: [Color] = AccountPalette.colors

    var body: some View {
        let hue = Self.hues[contact.stableHue % Self.hues.count]
        Group {
            if let symbol = contact.brandSymbol {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(hue.gradient)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.44, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            } else {
                Circle()
                    .fill(hue.opacity(0.18))
                    .overlay(Circle().strokeBorder(hue.opacity(0.22), lineWidth: 0.5))
                    .overlay {
                        Text(contact.initials)
                            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                            .foregroundStyle(hue)
                    }
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let account {
                AccountTile(account: account, size: size * 0.4, showsProvider: false)
                    .padding(1.5)
                    .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: size * 0.16, style: .continuous))
                    .offset(x: 3, y: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Badges

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 9, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 3.5)
            .frame(minWidth: 14, minHeight: 14)
            .background(Color.red.gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5).padding(-1.5))
            .accessibilityLabel(Text("\(count) unread"))
    }
}

/// A semantic tag: tinted, compact, readable on a selected row. `iconOnly` when space is short.
struct TagBadge: View {
    let tag: MessageTag
    var iconOnly = false
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let onSelection = prominence == .increased
        Group {
            if iconOnly {
                Image(systemName: tag.symbol).font(.system(size: 8.5, weight: .bold)).frame(width: 16)
            } else {
                Label {
                    Text(tag.title)
                } icon: {
                    Image(systemName: tag.symbol).font(.system(size: 8, weight: .bold))
                }
                .labelStyle(BadgeLabelStyle())
                .padding(.horizontal, 5)
            }
        }
        .font(Typography.badge)
        .foregroundStyle(onSelection ? Color.white : tag.tint)
        .frame(height: 16)
        .help(tag.title)
        .background(
            (onSelection ? Color.white.opacity(0.22) : tag.tint.opacity(0.13)),
            in: .rect(cornerRadius: Radius.badge, style: .continuous))
    }
}

private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

/// The code itself, copyable from wherever it is shown.
struct CodeChip: View {
    let code: VerificationCode
    var showsAction = true
    @State private var copied = false
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let onSelection = prominence == .increased
        Button {
            Clipboard.copySecret(code.value)
            withAnimation(.snappy) { copied = true }
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(.snappy) { copied = false }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: copied ? "checkmark" : "key.fill")
                    .font(.system(size: 8.5, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                Text(code.grouped).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                if showsAction || copied {
                    Text(copied ? "Copied" : "Copy")
                        .font(.system(size: 10.5, weight: .medium))
                        .opacity(0.7)
                        .contentTransition(.opacity)
                }
            }
            .foregroundStyle(onSelection ? Color.white : Color.teal)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(
                onSelection ? Color.white.opacity(0.22) : Color.teal.opacity(copied ? 0.2 : 0.12),
                in: .rect(cornerRadius: Radius.badge, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Copy \(code.value)")
        .accessibilityLabel(Text(copied ? "Code copied" : "Copy code \(code.value)"))
    }
}

/// Keyboard shortcut glyphs, drawn like the keys they name.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4.5)
            .frame(minWidth: 18, minHeight: 17)
            .background(Color.quietFill, in: .rect(cornerRadius: 4.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(Color.hairline, lineWidth: 0.5))
    }
}

/// Marks everything simulated in this phase. Never removed silently.
struct DemoBadge: View {
    var text: LocalizedStringKey = "Demo"

    var body: some View {
        Label(text, systemImage: "flask")
            .labelStyle(BadgeLabelStyle())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(Color.quietFill, in: Capsule())
            .help("Simulated content for the visual review. No model was used.")
    }
}

struct UnreadDot: View {
    var body: some View {
        Circle().fill(Color.accentColor).frame(width: 7, height: 7).accessibilityLabel(Text("Unread"))
    }
}

// MARK: - Buttons

/// Icon or small text buttons that only show a fill on hover and press.
struct QuietButtonStyle: ButtonStyle {
    var padding = EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6)

    func makeBody(configuration: Configuration) -> some View {
        QuietButton(configuration: configuration, padding: padding)
    }

    private struct QuietButton: View {
        let configuration: Configuration
        let padding: EdgeInsets
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .padding(padding)
                .background(
                    configuration.isPressed ? Color.pressedFill : hovering ? Color.hoverFill : .clear,
                    in: .rect(cornerRadius: Radius.control, style: .continuous))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(.rect(cornerRadius: Radius.control))
                .onHover { hovering = $0 }
                .animation(.snappy(duration: 0.15), value: hovering)
        }
    }
}

/// Compact bordered capsule for contextual reader controls.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillButton(configuration: configuration)
    }

    private struct PillButton: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Typography.control)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    configuration.isPressed ? Color.pressedFill : hovering ? Color.hoverFill : Color.quietFill,
                    in: .rect(cornerRadius: Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(Color.hairline, lineWidth: 0.5))
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
}

// MARK: - Clipboard

enum Clipboard {
    /// Marked concealed and transient so clipboard managers skip one-time codes.
    static func copySecret(_ string: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes(
            [.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
             NSPasteboard.PasteboardType("org.nspasteboard.TransientType")],
            owner: nil)
        pasteboard.setString(string, forType: .string)
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
    }

    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
