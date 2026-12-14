import AppKit
import SwiftUI

/// System accessibility settings, with Debug-only launch overrides so each path can be reviewed.
enum AccessibilitySettings {
    static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || override("PliReduceTransparency")
    }
    static var increaseContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast || override("PliIncreaseContrast")
    }
    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || override("PliReduceMotion")
    }

    private static func override(_ key: String) -> Bool {
        #if DEBUG
            UserDefaults.standard.bool(forKey: key)
        #else
            false
        #endif
    }
}

/// Liquid Glass for floating panels, with a legibility layer so busy content behind never competes
/// with labels. Solid when Reduce Transparency is on; outlined when Increase Contrast is on.
struct FloatingPanelBackground: ViewModifier {
    var cornerRadius: CGFloat = Radius.panel
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let contrast = AccessibilitySettings.increaseContrast
        Group {
            if AccessibilitySettings.reduceTransparency {
                content.background(Surface.raised, in: shape)
            } else {
                content
                    .background(Surface.raised.opacity(colorScheme == .dark ? 0.78 : 0.62), in: shape)
                    .glassEffect(.regular, in: shape)
            }
        }
        .overlay(shape.strokeBorder(contrast ? Color.primary.opacity(0.45) : Color.hairline, lineWidth: contrast ? 1 : 0.5))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.16), radius: 28, y: 12)
    }
}

extension View {
    func floatingPanel(cornerRadius: CGFloat = Radius.panel) -> some View {
        modifier(FloatingPanelBackground(cornerRadius: cornerRadius))
    }
}
