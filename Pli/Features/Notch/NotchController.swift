import AppKit
import MailEngine
import SwiftUI

/// What the notch shows: one code, who sent it, and to which account.
struct CodeAlert: Equatable {
    var sender: Contact
    var account: Account
    var code: VerificationCode
}

extension DemoMailbox {
    static let simulatedCodeAlert = CodeAlert(
        sender: harbor, account: accounts[1], code: VerificationCode(value: "731052"))
    static let secondSimulatedCodeAlert = CodeAlert(
        sender: cardinal, account: accounts[3], code: VerificationCode(value: "K7QM2X"))
}

/// Settings the notch reads. Stored with `@AppStorage` under these keys.
enum NotchPreferences {
    static let dismissKey = "notch.dismissAfter"
    static let enabledKey = "notch.enabled"
    /// Seconds; 0 keeps the code until it is copied or closed.
    static let dismissChoices: [Double] = [5, 8, 12, 0]
    static let defaultDismiss: Double = 8
}

@Observable
final class NotchState {
    enum Phase { case hidden, compact, expanded }

    var queue = NotchQueue<CodeAlert>()
    var phase: Phase = .hidden
    var copied = false
    var isHovering = false
    /// Remaining fraction of the dismiss countdown, 1 → 0.
    var remaining: Double = 1
    var notchSize = CGSize(width: 185, height: 32)
    var shapeSize = CGSize(width: NotchPlacement.width, height: 150)
    var hasNotch = true

    var alert: CodeAlert? { queue.current }
}

/// Shows sign-in codes from the notch without taking focus from the app you're typing in.
final class NotchController {
    static let shared = NotchController()

    /// Transparent room around the shape so its shadow fades out instead of ending at the window edge.
    static let shadowMargin: CGFloat = 36

    let state = NotchState()
    private(set) var panel: NSPanel?
    private var countdown: Task<Void, Never>?
    private var sequence: Task<Void, Never>?
    /// The shape's frame in screen coordinates, for hover detection.
    private var shapeFrame: CGRect = .zero

    var isVisible: Bool { panel?.isVisible == true && state.phase != .hidden }

    var targetScreen: NSScreen? {
        let screens = NSScreen.screens
        guard let target = NotchPlacement.target(in: screens.map(Self.info)) else { return nil }
        return screens.first { Self.info($0) == target }
    }

    static func info(_ screen: NSScreen) -> ScreenInfo {
        var notch: CGRect?
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = CGRect(
                x: left.maxX, y: screen.frame.maxY - screen.safeAreaInsets.top,
                width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        }
        return ScreenInfo(frame: screen.frame, visibleFrame: screen.visibleFrame, notch: notch, hasMenuBar: screen == NSScreen.screens.first)
    }

    // MARK: Presenting

    func present(_ alert: CodeAlert) {
        guard UserDefaults.standard.object(forKey: NotchPreferences.enabledKey) as? Bool ?? true else { return }
        let wasVisible = isVisible
        state.queue.push(alert)
        state.copied = false
        announce(alert)
        if wasVisible {
            // A new code while one is showing: swap content, restart the countdown, keep the shape.
            startCountdown()
            return
        }
        guard let screen = targetScreen else { return }
        let layout = NotchPlacement.layout(on: Self.info(screen), forceFallback: Self.forceFallback)
        shapeFrame = layout.frame
        state.notchSize = layout.notch
        state.shapeSize = layout.frame.size
        state.hasNotch = layout.hasNotch

        let margin = Self.shadowMargin
        let panel = self.panel ?? makePanel()
        panel.setFrame(
            NSRect(x: layout.frame.minX - margin, y: layout.frame.minY - margin,
                   width: layout.frame.width + 2 * margin, height: layout.frame.height + margin),
            display: false)
        state.phase = .hidden
        state.remaining = 1
        panel.orderFrontRegardless()

        sequence?.cancel()
        sequence = Task {
            if AccessibilitySettings.reduceMotion {
                withAnimation(.easeInOut(duration: 0.2)) { state.phase = .expanded }
            } else {
                // Two beats, like the hardware: wings first, then the card.
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) { state.phase = .compact }
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }  // a dismissal or hold during the first beat wins
                withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { state.phase = .expanded }
            }
        }
        startCountdown()
    }

    func copy() {
        guard let alert = state.alert else { return }
        Clipboard.copySecret(alert.code.value)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        withAnimation(.snappy) { state.copied = true }
        countdown?.cancel()
        sequence?.cancel()
        sequence = Task {
            try? await Task.sleep(for: .milliseconds(750))  // long enough to read "Copied"
            guard !Task.isCancelled else { return }
            if state.queue.removeCurrent() != nil {
                withAnimation(.snappy) { state.copied = false }
                startCountdown()
            } else {
                await fold()
            }
        }
    }

    func dismiss() {
        countdown?.cancel()
        sequence?.cancel()
        sequence = Task { await fold() }
    }

    #if DEBUG
        /// Review only: stops the sequence on its first beat so the wings can be inspected.
        func holdCompact() {
            sequence?.cancel()
            countdown?.cancel()
            withAnimation(.snappy) { state.phase = .compact }
        }
    #endif

    func showNext() { withAnimation(.snappy) { state.queue.next() }; startCountdown() }
    func showPrevious() { withAnimation(.snappy) { state.queue.previous() }; startCountdown() }

    /// Card → wings → gone, then the codes are forgotten.
    private func fold() async {
        if !AccessibilitySettings.reduceMotion {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.95)) { state.phase = .compact }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }  // a new code arrived while folding
        }
        withAnimation(.easeOut(duration: 0.2)) { state.phase = .hidden }
        try? await Task.sleep(for: .milliseconds(260))
        guard state.phase == .hidden else { return }
        panel?.orderOut(nil)
        state.queue.removeAll()
        state.copied = false
    }

    // MARK: Countdown

    private func startCountdown() {
        countdown?.cancel()
        state.remaining = 1
        let seconds = Self.dismissDelay
        guard seconds > 0 else { return }
        countdown = Task {
            let step = 0.05
            var elapsed = 0.0
            while elapsed < seconds {
                try? await Task.sleep(for: .seconds(step))
                if Task.isCancelled { return }
                // The real pointer position, so the pause works although the panel never becomes key.
                let hovering = shapeFrame.contains(NSEvent.mouseLocation)
                if hovering != state.isHovering { state.isHovering = hovering }
                if !hovering { elapsed += step }
                state.remaining = max(0, 1 - elapsed / seconds)
            }
            dismiss()
        }
    }

    static var dismissDelay: Double {
        #if DEBUG
            if let override = UserDefaults.standard.object(forKey: "PliNotchDelay") as? Double { return override }
        #endif
        return UserDefaults.standard.object(forKey: NotchPreferences.dismissKey) as? Double ?? NotchPreferences.defaultDismiss
    }

    static var forceFallback: Bool {
        #if DEBUG
            UserDefaults.standard.bool(forKey: "PliForceNoNotch")
        #else
            false
        #endif
    }

    /// Spoken by VoiceOver; the code is never written to logs.
    private func announce(_ alert: CodeAlert) {
        let spoken = alert.code.value.map(String.init).joined(separator: " ")
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: String(localized: "Sign-in code from \(alert.sender.name): \(spoken)"),
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }

    private func makePanel() -> NSPanel {
        let panel = NotchPanel()
        let host = FirstClickHostingView(rootView: NotchView(controller: self))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        return panel
    }
}

/// Borderless and non-activating: it floats over the menu bar and never becomes key,
/// so the app you're typing in keeps the keyboard.
private final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        setAccessibilitySubrole(.floatingWindow)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A click on the code works the first time, without first activating the app.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
