import MailEngine
import SwiftUI

/// Grows out of the notch: same black, ears that meet the menu bar, rounded bottom.
/// Compact = two wings beside the camera; expanded = the card with the code.
struct NotchView: View {
    let controller: NotchController
    private var state: NotchState { controller.state }

    private static let wing: CGFloat = 46

    var body: some View {
        let margin = NotchController.shadowMargin
        ZStack(alignment: .top) {
            NotchShape(earRadius: state.hasNotch ? 10 : 0, bottomRadius: bottomRadius)
                .fill(Color.black)
                .frame(width: shapeSize.width, height: shapeSize.height)
                .shadow(color: .black.opacity(state.phase == .expanded ? 0.3 : 0), radius: 14, y: 6)
                .opacity(state.phase == .hidden && !state.hasNotch ? 0 : 1)

            if state.phase == .compact, let alert = state.alert {
                compact(alert)
                    .frame(width: shapeSize.width, height: shapeSize.height)
                    .transition(.opacity)
            }
            if state.phase == .expanded, let alert = state.alert {
                expanded(alert)
                    .padding(.top, state.hasNotch ? state.notchSize.height + 8 : 16)
                    .padding(.horizontal, 26)
                    .frame(width: state.shapeSize.width, height: state.shapeSize.height, alignment: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
                    .id(alert.code.value)  // a new code cross-fades in
            }
        }
        .frame(width: state.shapeSize.width + 2 * margin, height: state.shapeSize.height + margin, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var shapeSize: CGSize {
        switch state.phase {
        case .hidden: state.notchSize
        case .compact: CGSize(width: state.notchSize.width + 2 * Self.wing, height: state.notchSize.height)
        case .expanded: state.shapeSize
        }
    }

    private var bottomRadius: CGFloat {
        switch state.phase {
        case .expanded: 26
        case .compact: state.hasNotch ? 12 : 17
        case .hidden: state.hasNotch ? 10 : 17
        }
    }

    // MARK: Compact

    private func compact(_ alert: CodeAlert) -> some View {
        HStack(spacing: 0) {
            SenderAvatar(contact: alert.sender, size: 20)
                .frame(width: Self.wing)
            Spacer(minLength: state.hasNotch ? state.notchSize.width : 8)
            Image(systemName: state.copied ? "checkmark.circle.fill" : "key.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(state.copied ? Color.green : Color.teal)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.wing)
        }
        .padding(.top, state.hasNotch ? 0 : 0)
        .accessibilityHidden(true)
    }

    // MARK: Expanded

    private func expanded(_ alert: CodeAlert) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                SenderAvatar(contact: alert.sender, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(alert.sender.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    HStack(spacing: 5) {
                        AccountTile(account: alert.account, size: 10, showsProvider: false)
                        Text("Sign-in code · \(alert.account.name)")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if state.queue.count > 1 {
                    HStack(spacing: 2) {
                        Button { controller.showPrevious() } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel(Text("Previous code"))
                        Text("\(state.queue.position) of \(state.queue.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                        Button { controller.showNext() } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel(Text("Next code"))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(.white.opacity(0.12), in: Capsule())
                }
                Button { controller.dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Dismiss"))
            }

            HStack(alignment: .center, spacing: 12) {
                CodeDigits(code: alert.code)
                Spacer()
                Button { controller.copy() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: state.copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                        Text(state.copied ? "Copied" : "Copy")
                            .font(.system(size: 13, weight: .semibold))
                            .contentTransition(.opacity)
                    }
                    .foregroundStyle(state.copied ? Color.black : Color.white)
                    .padding(.horizontal, 15)
                    .frame(height: 32)
                    .background(state.copied ? Color.green : Color.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(state.copied ? "Copied" : "Copy code"))
            }

            // The countdown pauses while the pointer rests on the card.
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white.opacity(state.isHovering ? 0.3 : 0.5))
                            .frame(width: proxy.size.width * state.remaining)
                    }
            }
            .frame(height: 2)
            .opacity(state.copied || NotchController.dismissDelay == 0 ? 0 : 1)
            .accessibilityHidden(true)
        }
    }
}

/// The code in SF Pro Rounded, grouped in threes with a real gap, never a typed space.
private struct CodeDigits: View {
    let code: VerificationCode

    var body: some View {
        let characters = Array(code.value)
        let split = characters.count == 6 || characters.count == 8 ? characters.count / 2 : characters.count
        HStack(spacing: 11) {
            Text(String(characters.prefix(split)))
            if split < characters.count { Text(String(characters.dropFirst(split))) }
        }
        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
        .tracking(2)
        .foregroundStyle(.white)
        .accessibilityElement()
        .accessibilityLabel(Text(code.value.map(String.init).joined(separator: " ")))
    }
}

nonisolated struct NotchShape: Shape {
    var earRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(earRadius, bottomRadius) }
        set { (earRadius, bottomRadius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.width / 4)
        let bottom = min(bottomRadius, (rect.width - 2 * ear) / 2, rect.height / 2)
        var path = Path()
        if ear > 0 {
            // Concave ears blend the panel into the menu bar edge, like the notch itself.
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear), control: CGPoint(x: rect.maxX - ear, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.maxY - bottom))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - ear - bottom, y: rect.maxY), control: CGPoint(x: rect.maxX - ear, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + ear + bottom, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX + ear, y: rect.maxY - bottom), control: CGPoint(x: rect.minX + ear, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + ear, y: rect.minY + ear))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.minX + ear, y: rect.minY))
            path.closeSubpath()
            return path
        }
        return Path(roundedRect: rect, cornerRadius: bottom, style: .continuous)
    }
}
