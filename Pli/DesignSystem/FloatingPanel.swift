import AppKit
import SwiftUI

/// System accessibility settings, which Pli's own preferences can only strengthen, never relax.
/// Debug-only launch overrides let each path be reviewed.
enum AccessibilitySettings {
    static let reduceTransparencyKey = "accessibility.reduceTransparency"
    static let increaseContrastKey = "accessibility.increaseContrast"
    static let reduceMotionKey = "accessibility.reduceMotion"

    static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || preference(reduceTransparencyKey)
            || override("PliReduceTransparency")
    }
    static var increaseContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast || preference(increaseContrastKey)
            || override("PliIncreaseContrast")
    }
    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || preference(reduceMotionKey) || override("PliReduceMotion")
    }

    private static func preference(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }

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
    // Observed so panels update as soon as the preference changes.
    @AppStorage(AccessibilitySettings.reduceTransparencyKey) private var solid = false
    @AppStorage(AccessibilitySettings.increaseContrastKey) private var outlined = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let contrast = outlined || AccessibilitySettings.increaseContrast
        Group {
            if solid || AccessibilitySettings.reduceTransparency {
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
