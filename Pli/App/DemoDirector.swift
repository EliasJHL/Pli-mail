#if DEBUG
    import AppKit
    import ImageIO
    import MailEngine
    import MailStore
    import MailSync
    import MailTransport
    import OSLog
    import ScreenCaptureKit
    import SwiftUI
    import UniformTypeIdentifiers

    /// Review harness: puts the app in a known state from launch arguments, verifies behaviour, captures it.
    ///
    ///     Pli -PliScene code -PliAppearance dark -PliCapture code-dark
    ///
    /// Every interaction goes through the same code path as its control. Results print as
    /// "Verified: …" or "Check failed: …". Captures land in ~/Downloads/PliCaptures. Debug builds only.
    enum DemoDirector {
        enum Scene: String {
            case inbox, narrow, newsletter, newsletterEnd, code, summary, palette, commands, translate, gallery, about
            case composer, writingTools, proposalApplied
            case intelligence, intelligenceUnavailable
            case notch, notchCompact, notchCopied, notchQueue, notchNoNotch, notchFullscreen
            case notchHover, notchAutoDismiss, notchFocus, notchReducedMotion
            case menubar, menubarCopied
            case welcome, setup, setupForm, library, librarySyncing, libraryOffline, librarySignIn, libraryRetry
            case protonHelper
        }

        /// Scenes about real accounts run on an in-memory database, filled through the store's own
        /// sync path, with synchronization off: they never reach a server.
        static func makeModel() -> AppModel? {
            guard let scene = defaults.string(forKey: "PliScene").flatMap(Scene.init(rawValue:)) else { return nil }
            switch scene {
            case .welcome, .setup, .setupForm, .protonHelper:
                return AppModel(demo: false, library: MailLibrary(inMemory: true, autoSync: false))
            case .library, .librarySyncing, .libraryOffline, .librarySignIn, .libraryRetry:
                let library = MailLibrary(inMemory: true, autoSync: false)
                seed(library)
                return AppModel(demo: false, library: library)
            default:
                return AppModel(demo: true)
            }
        }

        static let reviewAccountID = "review-account"

        private static func seed(_ library: MailLibrary) {
            guard let store = library.store else { return }
            do {
                try store.save(StoredAccount(
                    id: reviewAccountID, name: "Fastmail", address: "test@example.com", provider: MailProvider.fastmail.rawValue,
                    paletteIndex: 1, monogram: "F", imapHost: "imap.example.com", imapPort: 993, username: "test@example.com",
                    authMethod: "password"))
                let folders = try store.syncMailboxes(accountId: reviewAccountID, [
                    DiscoveredMailbox(path: "INBOX", name: "Inbox", role: .inbox, isSelectable: true),
                    DiscoveredMailbox(path: "Sent", name: "Sent", role: .sent, isSelectable: true),
                ])
                guard let inbox = folders.first(where: { $0.role == .inbox })?.id else { return }
                let source = DemoMailbox.messages(now: .now).filter { $0.mailbox == .inbox && $0.accountID == DemoMailbox.accounts[1].id }
                let incoming = source.enumerated().map { index, message in
                    var parsed = ParsedMessage()
                    parsed.messageID = "\(message.id)@review.example"
                    parsed.subject = message.subject
                    parsed.from = message.sender
                    parsed.to = message.recipients
                    parsed.date = message.date
                    switch message.body {
                    case .text(let text): parsed.textBody = text
                    case .html(let html): parsed.htmlBody = html
                    }
                    parsed.hasListUnsubscribe = message.hasUnsubscribe
                    parsed.isBulk = message.hasUnsubscribe
                    return IncomingMessage(
                        uid: Int64(index + 1), isSeen: !message.isUnread, isFlagged: message.isFlagged, size: 2048,
                        internalDate: message.date, parsed: parsed)
                }
                try store.apply(MailboxBatch(mailboxId: inbox, uidValidity: 1, uidNext: Int64(incoming.count + 1), messages: incoming))
            } catch {
                report("Check failed: review database could not be seeded: \(error)")
            }
        }

        private static let log = Logger(subsystem: "app.pli", category: "review")
        static let reviewSize = NSSize(width: 1360, height: 840)
        private static let defaults = UserDefaults.standard

        static var isReviewing: Bool { defaults.string(forKey: "PliScene") != nil }

        static func run(_ model: AppModel) async {
            switch defaults.string(forKey: "PliAppearance") {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
            guard let scene = defaults.string(forKey: "PliScene").flatMap(Scene.init(rawValue:)) else { return }
            // Never activated: the review runs behind your windows and never takes the keyboard.
            if let main = window("main") {
                // Same size as every earlier review, whatever the last session saved.
                main.setFrame(NSRect(origin: main.frame.origin, size: reviewSize), display: true)
            }
            try? await Task.sleep(for: .milliseconds(500))

            var target: Target = .window("main")
            switch scene {
            case .welcome:
                check(model.showsWelcome, "first launch without accounts shows the welcome")
            case .protonHelper:
                // The embedded helper, inside the sandbox: starts, listens on 127.0.0.1, and is
                // reachable only with its pinned certificate. No Proton account is involved.
                do {
                    let server = try await ProtonBridge.serve(executable: MailLibrary.protonHelper)
                    let client = try await IMAPClient.connect(host: "127.0.0.1", port: server.port, pinnedSHA256: server.fingerprint)
                    check(await client.capabilities.contains("AUTH=PLAIN"), "the sandboxed Proton helper serves IMAP over pinned TLS")
                    await client.logout()
                    let wrongPin = try? await IMAPClient.connect(host: "127.0.0.1", port: server.port, pinnedSHA256: String(repeating: "0", count: 64))
                    check(wrongPin == nil, "a different certificate is refused")
                    await server.process.stop()
                    try? await Task.sleep(for: .milliseconds(300))
                    check(await !server.process.isRunning, "the helper stops with Pli")
                } catch {
                    report("Check failed: Proton helper: \(error)")
                }
                return finish()
            case .setup, .setupForm:
                model.setupProvider = scene == .setupForm
                    ? defaults.string(forKey: "PliSetupProvider").flatMap(AccountProvider.init(rawValue:)) ?? .iCloud : nil
                model.perform(.addAccount)
                try? await Task.sleep(for: .milliseconds(600))
            case .library, .librarySyncing, .libraryOffline, .librarySignIn, .libraryRetry:
                let id = reviewAccountID
                check(model.messages.contains { $0.id.hasPrefix("store-") } && !model.isDemo, "the list reads the local database")
                check(!model.canPerform(.archive) && !model.canPerform(.toggleFlag), "real mail is read-only")
                switch scene {
                case .librarySyncing:
                    model.library.reviewSet(.syncing(SyncProgress(mailbox: "Inbox", fetched: 75, total: 200)), for: id)
                case .libraryOffline: model.library.reviewSet(.offline, for: id, online: false)
                case .librarySignIn: model.library.reviewSet(.signInFailed, for: id)
                case .libraryRetry: model.library.reviewSet(.failed("The server stopped responding.", retryAt: .now + 60), for: id)
                default: model.library.reviewSet(.upToDate(.now - 120), for: id)
                }
                model.selectedMessageID = model.messages.first { $0.tags.contains(.code) }?.id ?? model.messages.first?.id
                try? await Task.sleep(for: .milliseconds(500))
                check(model.selectedMessage?.isUnread == true || model.selectedMessage == nil || !model.canModify,
                      "opening a real message doesn't mark it read on the server")
            case .inbox:
                model.selectedMessageID = "maya-launch"
            case .narrow:
                model.selectedMessageID = "harbor-code"
                if let main = window("main") {
                    main.setFrame(NSRect(origin: main.frame.origin, size: NSSize(width: 1040, height: 840)), display: true)
                }
            case .newsletter:
                model.selectedMessageID = "papertrail-82"
            case .newsletterEnd:
                model.selectedMessageID = "papertrail-82"
                try? await Task.sleep(for: .seconds(2))  // HTML measures itself first
                model.reviewScrollToEnd += 1
            case .code:
                model.selectedMessageID = "harbor-code"
                try? await Task.sleep(for: .milliseconds(500))
                if let message = model.message("harbor-code") { model.copyCode(for: message) }
                verifyClipboard("482913")
            case .summary:
                model.selectedMessageID = "maya-launch"
                if let message = model.message("maya-launch") { model.summarize(message) }
                try? await Task.sleep(for: .seconds(3))
            case .translate:
                model.selectedMessageID = "lucia-dinner"
                model.perform(.translate)
            case .palette, .commands:
                model.selectedMessageID = "maya-launch"
                model.perform(.commandPalette)
                try? await Task.sleep(for: .milliseconds(300))
                model.paletteQuery = scene == .commands ? ">" : ""
            case .gallery:
                model.openWindow?(id: "gallery")
                target = .window("gallery")
            case .about:
                model.openWindow?(id: "about")
                target = .window("about")
            case .composer, .writingTools, .proposalApplied:
                model.selectedMessageID = "maya-launch"
                model.compose(ComposeSeed(kind: .reply, messageID: "maya-launch"))
                target = .window("composer")
                if scene != .composer {
                    try? await Task.sleep(for: .seconds(1))
                    model.reviewWritingRequest = .proofread
                    try? await Task.sleep(for: .seconds(2.5))
                }
                if scene == .proposalApplied {
                    model.reviewApplyProposal += 1
                    try? await Task.sleep(for: .milliseconds(400))
                }
            case .intelligence, .intelligenceUnavailable:
                model.selectedMessageID = "maya-launch"
                model.isAssistantOpen = true
                try? await Task.sleep(for: .milliseconds(300))
                let inbox = model.messages.filter { $0.mailbox == .inbox }
                if scene == .intelligence {
                    model.assistant.run(.actionItems, message: model.selectedMessage, inbox: inbox, ai: model.ai)
                } else {
                    model.assistant.run(.question("Which vendor sent the most invoices this year?"), message: nil, inbox: inbox, ai: model.ai)
                }
                try? await Task.sleep(for: .seconds(3))
            case .notch, .notchCopied:
                NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
                target = .notch
                if scene == .notchCopied {
                    try? await Task.sleep(for: .seconds(1))
                    NotchController.shared.copy()  // same path as the Copy button
                    try? await Task.sleep(for: .milliseconds(300))
                    verifyClipboard("731052")
                }
            case .notchCompact:
                NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
                try? await Task.sleep(for: .milliseconds(120))
                NotchController.shared.holdCompact()  // hold the first beat for review
                try? await Task.sleep(for: .milliseconds(450))
                target = .notch
            case .notchQueue:
                NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
                try? await Task.sleep(for: .milliseconds(700))
                NotchController.shared.present(DemoMailbox.secondSimulatedCodeAlert)
                let state = NotchController.shared.state
                check(state.queue.count == 2 && state.alert == DemoMailbox.secondSimulatedCodeAlert,
                      "two codes queued, newest shown first")
                target = .notch
            case .notchNoNotch:
                NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
                check(!NotchController.shared.state.hasNotch, "fallback layout used when no notch is available")
                target = .notch
            case .notchFullscreen:
                if let main = window("main") {
                    main.toggleFullScreen(nil)
                    try? await Task.sleep(for: .seconds(2.2))
                    check(main.styleMask.contains(.fullScreen), "main window entered full screen")
                }
                NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
                try? await Task.sleep(for: .seconds(1))
                check(NotchController.shared.panel?.isOnActiveSpace == true, "notch panel is on the full-screen space")
                target = .notch
            case .notchHover:
                guard await waitUntilIdle() else { return finish() }
                await verifyHoverPause()
                target = .notch
            case .notchAutoDismiss:
                await verifyAutoDismiss()
                return finish()
            case .notchFocus:
                await verifyFocusPreserved(model)
                return finish()
            case .notchReducedMotion:
                await verifyReducedMotion()
                target = .notch
            case .menubar, .menubarCopied:
                model.openWindow?(id: "menubarPreview")
                try? await Task.sleep(for: .milliseconds(600))
                placeUnderStatusItem(window("menubarPreview"))
                if scene == .menubarCopied, let message = model.message("harbor-code") {
                    model.copyCode(for: message)  // same path as the row's copy button
                    try? await Task.sleep(for: .milliseconds(300))
                    verifyClipboard("482913")
                }
                target = .menuBar
            }

            guard let name = defaults.string(forKey: "PliCapture") else { return }
            let instant: Set<Scene> = [.notchCopied, .notchCompact, .notchHover]
            // (notchCompact already waited for its fade-in above)
            try? await Task.sleep(for: .seconds(instant.contains(scene) ? 0 : 1.2))
            if let id = target.windowID {
                // Prepared in the background; in front only for the instant of the capture, then quit.
                await requestForeground()
                window(id)?.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .milliseconds(350))  // controls redraw as active
            }
            await capture(target, name: name)
            if scene == .notchHover { restoreCursor() }
            if scene == .notchFullscreen { window("main")?.toggleFullScreen(nil); try? await Task.sleep(for: .seconds(1.5)) }
            finish()
        }

        /// Review-only overrides are removed so the next launch starts clean.
        /// Asks the capture script for one brief trip to the front, and waits for it (4 s at most).
        @discardableResult
        private static func requestForeground() async -> Bool {
            report("Ready")
            let deadline = ContinuousClock.now + .seconds(4)
            while !NSApp.isActive, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
            if !NSApp.isActive { report("Check failed: not frontmost at capture") }
            return NSApp.isActive
        }

        private static func finish() {
            for key in ["PliNotchDelay", "PliReduceMotion"] { defaults.removeObject(forKey: key) }
            // Saved window and column sizes would make the next capture differ from the last.
            for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix("NSWindow Frame") || key.hasPrefix("NSSplitView") || key.contains("SplitView") {
                defaults.removeObject(forKey: key)
            }
            // An open sheet can hold termination back; close it first, and never outlive the review.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) }
        }

        // MARK: Verifications

        private static func check(_ condition: Bool, _ what: String) {
            report(condition ? "Verified: \(what)" : "Check failed: \(what)")
        }

        /// Compares without printing the code itself.
        private static func verifyClipboard(_ expected: String) {
            check(NSPasteboard.general.string(forType: .string) == expected, "clipboard holds the copied code")
        }

        /// Scenes that move the pointer or take focus wait for a 3-second pause in input (up to 5 minutes),
        /// so they never fight a drag or a sentence being typed.
        private static func waitUntilIdle(seconds: Double = 3, timeout: Duration = .seconds(300)) async -> Bool {
            let anyInput = CGEventType(rawValue: ~0)!
            let deadline = ContinuousClock.now + timeout
            while ContinuousClock.now < deadline {
                if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) >= seconds { return true }
                try? await Task.sleep(for: .seconds(2))
            }
            report("Not run: the Mac was in constant use for 5 minutes")
            return false
        }

        private static var savedCursor: CGPoint?

        /// Moves the real pointer onto the card: the countdown must stop, then resume once it leaves.
        private static func verifyHoverPause() async {
            defaults.set(6.0, forKey: "PliNotchDelay")
            let notch = NotchController.shared
            notch.present(DemoMailbox.simulatedCodeAlert)
            try? await Task.sleep(for: .seconds(1.2))
            savedCursor = CGEvent(source: nil)?.location
            let card = notch.panel.map { frame in
                CGRect(x: frame.frame.midX - 60, y: frame.frame.maxY - 90, width: 120, height: 40)
            } ?? .zero
            warp(to: CGPoint(x: card.midX, y: card.midY))
            try? await Task.sleep(for: .milliseconds(400))
            let paused = notch.state.remaining
            try? await Task.sleep(for: .seconds(1.5))
            let stillPaused = notch.state.remaining
            check(notch.state.isHovering && abs(paused - stillPaused) < 0.01,
                  "countdown paused under the pointer (\(String(format: "%.2f", paused)) → \(String(format: "%.2f", stillPaused)))")
            if let savedCursor { warp(toGlobal: savedCursor) }
            try? await Task.sleep(for: .seconds(1))
            let resumed = notch.state.remaining
            check(!notch.state.isHovering && resumed < stillPaused - 0.05,
                  "countdown resumed after the pointer left (\(String(format: "%.2f", resumed)))")
            // Back on the card for the capture, so the paused state is what the review shows.
            warp(to: CGPoint(x: card.midX, y: card.midY))
            try? await Task.sleep(for: .milliseconds(300))
        }

        private static func restoreCursor() {
            if let savedCursor { warp(toGlobal: savedCursor) }
        }

        /// `point` in AppKit screen coordinates (origin bottom-left of the main display).
        private static func warp(to point: CGPoint) {
            let height = NSScreen.screens.first?.frame.height ?? 0
            CGWarpMouseCursorPosition(CGPoint(x: point.x, y: height - point.y))
        }

        private static func warp(toGlobal point: CGPoint) { CGWarpMouseCursorPosition(point) }

        private static func verifyAutoDismiss() async {
            defaults.set(2.0, forKey: "PliNotchDelay")
            let notch = NotchController.shared
            notch.present(DemoMailbox.simulatedCodeAlert)
            try? await Task.sleep(for: .seconds(1))
            let visibleBefore = notch.isVisible
            try? await Task.sleep(for: .seconds(2.6))
            check(visibleBefore && !notch.isVisible, "notch dismissed itself after the 2-second delay")
            check(notch.state.queue.count == 0, "dismissed codes are not retained")
        }

        private static func verifyFocusPreserved(_ model: AppModel) async {
            // Real keyboard focus needs Pli in front for these few seconds.
            await requestForeground()
            window("main")?.makeKeyAndOrderFront(nil)
            model.searchFocusRequest += 1
            try? await Task.sleep(for: .milliseconds(500))
            let keyBefore = NSApp.keyWindow
            let responderBefore = keyBefore?.firstResponder
            NotchController.shared.present(DemoMailbox.simulatedCodeAlert)
            try? await Task.sleep(for: .seconds(1))
            NotchController.shared.copy()
            try? await Task.sleep(for: .milliseconds(300))
            check(NotchController.shared.panel?.isKeyWindow == false, "notch panel never became key")
            check(NSApp.keyWindow === keyBefore && keyBefore != nil, "key window unchanged")
            check(keyBefore?.firstResponder === responderBefore, "text field kept keyboard focus")
        }

        private static func verifyReducedMotion() async {
            defaults.set(true, forKey: "PliReduceMotion")
            let notch = NotchController.shared
            notch.present(DemoMailbox.simulatedCodeAlert)
            var sawCompact = false
            for _ in 0..<10 {
                if notch.state.phase == .compact { sawCompact = true }
                try? await Task.sleep(for: .milliseconds(30))
            }
            check(AccessibilitySettings.reduceMotion && !sawCompact, "reduced motion skips the two-beat resize")
        }

        // MARK: Menu bar

        /// Puts the review panel where the real one opens: under Pli's status item.
        private static func placeUnderStatusItem(_ panel: NSWindow?) {
            guard let panel, let screen = NSScreen.screens.first else { return }
            let item = NSApp.windows.first { String(describing: type(of: $0)).contains("NSStatusBarWindow") }?.frame
            // With a notch, macOS hides status items that don't fit; then use the usual right-hand spot.
            let visibleItem = item.flatMap { screen.frame.insetBy(dx: 0, dy: -40).contains(CGPoint(x: $0.midX, y: $0.midY)) && $0.midX > screen.frame.midX ? $0 : nil }
            let x = (visibleItem?.midX ?? screen.frame.maxX - 180) - panel.frame.width / 2
            panel.setFrameTopLeftPoint(NSPoint(
                x: max(screen.frame.minX + 8, min(x, screen.frame.maxX - panel.frame.width - 8)), y: screen.visibleFrame.maxY - 6))
            report("Status item \(visibleItem == nil ? "hidden by the menu bar (no room beside the notch)" : "visible")")
            panel.orderFrontRegardless()
        }

        // MARK: Capture

        enum Target {
            case window(String), windowWithSheet(String), notch, menuBar

            var windowID: String? {
                switch self {
                case .window(let id), .windowWithSheet(let id): id
                case .notch, .menuBar: nil
                }
            }
        }

        private static func window(_ prefix: String) -> NSWindow? {
            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(prefix) == true && $0.isVisible }
        }

        private static func capture(_ target: Target, name: String) async {
            do {
                let image: CGImage
                switch target {
                case .window(let id):
                    image = try await capture(window: window(id))
                case .windowWithSheet(let id):
                    // A sheet is its own window: capture the region so it appears over its parent.
                    guard let parent = window(id), let screen = parent.screen else { throw CaptureError.noWindow }
                    let frame = parent.frame
                    image = try await captureRegion(of: screen, CGRect(
                        x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height))
                case .notch:
                    guard let screen = NotchController.shared.targetScreen else { return }
                    image = try await captureRegion(of: screen, CGRect(x: screen.frame.width / 2 - 360, y: 0, width: 720, height: 230))
                case .menuBar:
                    guard let screen = NSScreen.screens.first, let panel = window("menubarPreview") else { throw CaptureError.noWindow }
                    let frame = panel.frame
                    let rect = CGRect(x: frame.minX - 40, y: 0, width: frame.width + 80, height: screen.frame.maxY - frame.minY + 40)
                    image = try await captureRegion(of: screen, rect)
                }
                let url = try write(image, name: name)
                report("Captured \(url.path)")
            } catch {
                report("Capture failed: \(error)")
            }
        }

        /// To the unified log and to stderr, so the capture script can show it. Never includes codes.
        private static func report(_ text: String) {
            log.notice("\(text, privacy: .public)")
            FileHandle.standardError.write(Data((text + "\n").utf8))
        }

        enum CaptureError: Error { case noWindow, noDisplay, scaled }

        private static func capture(window: NSWindow?) async throws -> CGImage {
            guard let window else { throw CaptureError.noWindow }
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
                throw CaptureError.noWindow
            }
            let filter = SCContentFilter(desktopIndependentWindow: target)
            // A window caught mid-animation is drawn smaller than itself; such a capture is useless.
            if filter.contentRect.width < window.frame.width * 0.95 { throw CaptureError.scaled }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            configuration.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        }

        /// A region of a display, in display points from its top-left. Only the wallpaper, the menu bar
        /// and Pli are drawn: other apps' windows never appear in a capture.
        private static func captureRegion(of screen: NSScreen, _ rect: CGRect) async throws -> CGImage {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == number }) else { throw CaptureError.noDisplay }
            let system: Set<String> = [
                "com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter", "com.apple.systemuiserver",
                "com.apple.wallpaper.agent",
            ]
            let others = content.applications.filter {
                $0.processID != ProcessInfo.processInfo.processIdentifier && !system.contains($0.bundleIdentifier)
            }
            let filter = SCContentFilter(display: display, excludingApplications: others, exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = rect
            configuration.width = Int(rect.width * screen.backingScaleFactor)
            configuration.height = Int(rect.height * screen.backingScaleFactor)
            configuration.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        }

        private static func write(_ image: CGImage, name: String) throws -> URL {
            let folder = URL.downloadsDirectory.appending(path: "PliCaptures", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(name).png")
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
            return url
        }
    }

#endif
