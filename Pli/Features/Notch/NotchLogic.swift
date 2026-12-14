import CoreGraphics
import Foundation

/// Codes waiting to be shown. The newest is shown first; copied or dismissed codes are dropped
/// at once, so nothing is kept longer than it is on screen.
struct NotchQueue<Item: Equatable> {
    private(set) var items: [Item] = []
    private(set) var index = 0

    var current: Item? { items.indices.contains(index) ? items[index] : nil }
    var count: Int { items.count }
    var position: Int { index + 1 }

    mutating func push(_ item: Item) {
        items.insert(item, at: 0)
        index = 0
    }

    mutating func next() { if !items.isEmpty { index = (index + 1) % items.count } }
    mutating func previous() { if !items.isEmpty { index = (index - 1 + items.count) % items.count } }

    /// Removes the item on screen and returns the next one to show, if any.
    @discardableResult
    mutating func removeCurrent() -> Item? {
        guard items.indices.contains(index) else { return nil }
        items.remove(at: index)
        index = min(index, max(items.count - 1, 0))
        return current
    }

    mutating func removeAll() {
        items.removeAll()
        index = 0
    }
}

/// A screen as the notch sees it, in global coordinates (origin bottom-left, like `NSScreen`).
struct ScreenInfo: Equatable {
    var frame: CGRect
    var visibleFrame: CGRect
    /// The camera housing, when the display has one.
    var notch: CGRect?
    var hasMenuBar: Bool
}

/// Where the code appears. Pure, so multi-display rules are tested without the displays.
enum NotchPlacement {
    static let width: CGFloat = 420
    static let expandedHeightBelowNotch: CGFloat = 122
    static let fallbackHeight: CGFloat = 124

    /// The display with a notch wins (that is where people look for codes); otherwise the menu bar display.
    static func target(in screens: [ScreenInfo]) -> ScreenInfo? {
        screens.first { $0.notch != nil } ?? screens.first(where: \.hasMenuBar) ?? screens.first
    }

    /// The shape's frame on screen and whether it grows out of a real notch.
    static func layout(on screen: ScreenInfo, forceFallback: Bool = false) -> (frame: CGRect, notch: CGSize, hasNotch: Bool) {
        if let notch = screen.notch, !forceFallback {
            let height = notch.height + expandedHeightBelowNotch
            let frame = CGRect(x: notch.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
            return (frame, notch.size, true)
        }
        // No notch: a floating pill just under the menu bar, centred on the display.
        let frame = CGRect(
            x: screen.frame.midX - width / 2, y: screen.visibleFrame.maxY - fallbackHeight - 8,
            width: width, height: fallbackHeight)
        return (frame, CGSize(width: 200, height: 34), false)
    }
}
