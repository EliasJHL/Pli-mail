import AppKit
import SwiftUI

enum ParagraphStyle: String, CaseIterable {
    case title, heading, body

    var title: String {
        switch self {
        case .title: String(localized: "Title")
        case .heading: String(localized: "Heading")
        case .body: String(localized: "Body")
        }
    }

    var font: NSFont {
        switch self {
        case .title: .systemFont(ofSize: 20, weight: .semibold)
        case .heading: .systemFont(ofSize: 16, weight: .semibold)
        case .body: .systemFont(ofSize: 14)
        }
    }
}

/// Drives the composer's text view. Every change goes through the text view's undo manager,
/// and the formatting bar reads the selection's current attributes from here.
@Observable
final class EditorController {
    @ObservationIgnored weak var textView: NSTextView?
    let baseFont = ParagraphStyle.body.font

    private(set) var isBold = false
    private(set) var isItalic = false
    private(set) var isUnderlined = false
    private(set) var isStruck = false
    private(set) var paragraphStyle = ParagraphStyle.body
    private(set) var selectedRange = NSRange(location: 0, length: 0)

    var text: String { textView?.string ?? "" }

    var selectedText: String {
        guard let view = textView, selectedRange.length > 0 else { return "" }
        return (view.string as NSString).substring(with: selectedRange)
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        return [.font: baseFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
    }

    func setText(_ text: String) {
        guard let view = textView, let storage = view.textStorage else { return }
        replace(NSRange(location: 0, length: storage.length), with: text)
    }

    /// Replaces a range as one undoable edit.
    func replace(_ range: NSRange, with text: String) {
        guard let view = textView, let storage = view.textStorage, NSMaxRange(range) <= storage.length else { return }
        guard view.shouldChangeText(in: range, replacementString: text) else { return }
        storage.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: baseAttributes))
        view.didChangeText()
        view.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    func undo() { textView?.undoManager?.undo() }

    func toggle(_ trait: NSFontDescriptor.SymbolicTraits) {
        apply { attributes in
            let font = attributes[.font] as? NSFont ?? self.baseFont
            var traits = font.fontDescriptor.symbolicTraits
            if traits.contains(trait) { traits.remove(trait) } else { traits.insert(trait) }
            attributes[.font] = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
        }
    }

    func toggle(_ key: NSAttributedString.Key) {
        apply { attributes in
            let isOn = (attributes[key] as? Int ?? 0) != 0
            attributes[key] = isOn ? nil : NSUnderlineStyle.single.rawValue
        }
    }

    /// Applies a paragraph style to every paragraph the selection touches.
    func apply(_ style: ParagraphStyle) {
        guard let view = textView, let storage = view.textStorage else { return }
        let paragraphs = (storage.string as NSString).paragraphRange(for: view.selectedRange())
        guard paragraphs.length > 0 else {
            view.typingAttributes[.font] = style.font
            refreshState()
            return
        }
        guard view.shouldChangeText(in: paragraphs, replacementString: nil) else { return }
        storage.addAttribute(.font, value: style.font, range: paragraphs)
        view.didChangeText()
        refreshState()
    }

    func clearFormatting() {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange().length > 0 ? view.selectedRange() : NSRange(location: 0, length: storage.length)
        guard view.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.setAttributes(baseAttributes, range: range)
        view.didChangeText()
        view.typingAttributes = baseAttributes
        refreshState()
    }

    /// Prefixes the selected lines with bullets or numbers.
    func insertList(numbered: Bool) {
        guard let view = textView, let storage = view.textStorage else { return }
        let lines = (storage.string as NSString).lineRange(for: view.selectedRange())
        let original = (storage.string as NSString).substring(with: lines)
        let listed = original.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
            line.isEmpty ? "" : (numbered ? "\(index + 1). " : "• ") + line
        }.joined(separator: "\n")
        guard view.shouldChangeText(in: lines, replacementString: listed) else { return }
        storage.replaceCharacters(in: lines, with: NSAttributedString(string: listed, attributes: baseAttributes))
        view.didChangeText()
    }

    func focus() { textView?.window?.makeFirstResponder(textView) }

    /// Reads the attributes at the selection so the formatting bar shows what is on.
    func refreshState() {
        guard let view = textView, let storage = view.textStorage else { return }
        selectedRange = view.selectedRange()
        let attributes: [NSAttributedString.Key: Any]
        if selectedRange.length > 0 {
            attributes = storage.attributes(at: selectedRange.location, effectiveRange: nil)
        } else {
            attributes = view.typingAttributes
        }
        let font = attributes[.font] as? NSFont ?? baseFont
        let traits = font.fontDescriptor.symbolicTraits
        isBold = traits.contains(.bold)
        isItalic = traits.contains(.italic)
        isUnderlined = (attributes[.underlineStyle] as? Int ?? 0) != 0
        isStruck = (attributes[.strikethroughStyle] as? Int ?? 0) != 0
        paragraphStyle = ParagraphStyle.allCases.first { $0.font.pointSize == font.pointSize } ?? .body
    }

    /// Applies to the selection, or to what the user types next when nothing is selected.
    private func apply(_ change: @escaping (inout [NSAttributedString.Key: Any]) -> Void) {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange()
        guard range.length > 0 else {
            var typing = view.typingAttributes
            change(&typing)
            view.typingAttributes = typing
            refreshState()
            return
        }
        guard view.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            var updated = attributes
            change(&updated)
            storage.setAttributes(updated, range: subrange)
        }
        storage.endEditing()
        view.didChangeText()
        refreshState()
    }
}

struct RichTextEditor: NSViewRepresentable {
    @Binding var text: String
    let controller: EditorController

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, controller: controller) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: Space.xl + 2, height: Space.l + 2)
        textView.isContinuousSpellCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.typingAttributes = controller.baseAttributes
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: controller.baseAttributes))
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel(String(localized: "Message body"))
        controller.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        controller.setText(text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        private let text: Binding<String>
        private let controller: EditorController

        init(text: Binding<String>, controller: EditorController) {
            self.text = text
            self.controller = controller
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }

        func textViewDidChangeSelection(_ notification: Notification) { controller.refreshState() }
    }
}

/// Wraps tokens onto as many lines as needed; the last subview takes the rest of its line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        let rows = arrange(subviews, width: width)
        let height = rows.map(\.height).reduce(0, +) + CGFloat(max(rows.count - 1, 0)) * lineSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.items {
                let isLast = index == subviews.count - 1
                let width = isLast ? max(bounds.maxX - x, size.width) : size.width
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(width: width, height: size.height))
                x += width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(items: [(Int, CGSize)], height: CGFloat)] {
        var rows: [(items: [(Int, CGSize)], height: CGFloat)] = [([], 0)]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                rows.append(([], 0))
                x = 0
            }
            rows[rows.count - 1].items.append((index, size))
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            x += size.width + spacing
        }
        return rows
    }
}
