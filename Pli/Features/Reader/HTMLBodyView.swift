import SwiftUI
import WebKit

/// Renders HTML mail with its own scripts disabled and every remote load blocked.
/// The view sizes itself to its content so the reader scrolls as one page.
struct HTMLBodyView: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let view = PageWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.underPageBackgroundColor = .clear
        view.onWidthChange = { [weak coordinator = context.coordinator, weak view] in
            if let view { coordinator?.measure(view) }
        }
        context.coordinator.load(html, in: view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if context.coordinator.loadedHTML != html { context.coordinator.load(html, in: view) }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let height: Binding<CGFloat>
        private(set) var loadedHTML: String?

        init(height: Binding<CGFloat>) { self.height = height }

        func load(_ html: String, in view: WKWebView) {
            loadedHTML = html
            Task {
                if let rules = await RemoteContentRules.shared() {
                    view.configuration.userContentController.removeAllContentRuleLists()
                    view.configuration.userContentController.add(rules)
                }
                view.loadHTMLString(html, baseURL: nil)
            }
        }

        func measure(_ view: WKWebView) {
            // Runs in the app's own content world; the page's scripts stay disabled.
            view.evaluateJavaScript("document.documentElement.scrollHeight") { [height] result, _ in
                if let value = result as? Double, value > 0 { height.wrappedValue = ceil(value) }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { measure(webView) }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
            -> WKNavigationActionPolicy
        {
            // Links open in the browser, never inside the message.
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

/// Lets scroll gestures reach the reader's scroll view, and reports width changes for re-measuring.
private final class PageWebView: WKWebView {
    var onWidthChange: (() -> Void)?

    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { onWidthChange?() }
    }
}

/// Blocks every http(s) request a message makes: tracking pixels, remote images, fonts.
enum RemoteContentRules {
    private static var cached: WKContentRuleList?

    static func shared() async -> WKContentRuleList? {
        if let cached { return cached }
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#
        cached = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "block-remote-content", encodedContentRuleList: rules)
        return cached
    }
}
