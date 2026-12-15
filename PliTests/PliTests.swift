import CoreGraphics
import Foundation
import MailEngine
import Testing

@testable import Pli

@Suite struct NotchQueueTests {
    @Test func newestCodeIsShownFirst() {
        var queue = NotchQueue<String>()
        queue.push("482913")
        queue.push("731052")
        #expect(queue.current == "731052")
        #expect(queue.count == 2)
    }

    @Test func removingShowsTheNextCodeThenNothing() {
        var queue = NotchQueue<String>()
        queue.push("a")
        queue.push("b")
        #expect(queue.removeCurrent() == "a")
        #expect(queue.removeCurrent() == nil)
        #expect(queue.count == 0)
    }

    @Test func navigationWraps() {
        var queue = NotchQueue<String>()
        ["a", "b", "c"].forEach { queue.push($0) }
        queue.previous()
        #expect(queue.current == "a")
        queue.next()
        #expect(queue.current == "c")
    }
}

@Suite struct NotchPlacementTests {
    let builtIn = ScreenInfo(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
        notch: CGRect(x: 663, y: 944, width: 186, height: 38), hasMenuBar: false)
    let external = ScreenInfo(
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
        notch: nil, hasMenuBar: true)

    @Test func prefersTheDisplayWithANotch() {
        #expect(NotchPlacement.target(in: [external, builtIn]) == builtIn)
    }

    @Test func fallsBackToTheMenuBarDisplay() {
        var lid = builtIn
        lid.notch = nil
        #expect(NotchPlacement.target(in: [lid, external]) == external)
    }

    @Test func growsFromTheNotchCentre() {
        let layout = NotchPlacement.layout(on: builtIn)
        #expect(layout.hasNotch)
        #expect(layout.frame.midX == builtIn.notch!.midX)
        #expect(layout.frame.maxY == builtIn.frame.maxY)
    }

    @Test func withoutNotchSitsBelowTheMenuBar() {
        let layout = NotchPlacement.layout(on: external)
        #expect(!layout.hasNotch)
        #expect(layout.frame.maxY <= external.visibleFrame.maxY)
        #expect(layout.frame.midX == external.frame.midX)
    }
}

@Suite struct ReaderAndListTests {
    @Test func listPreviewNeverRepeatsTheCode() {
        let model = AppModel(demo: true)
        let code = model.message("harbor-code")
        #expect(code?.verificationCode?.value == "482913")
        #expect(code?.previewWithoutCode.contains("482913") == false)
    }

    @Test func onlyHTMLMessagesClaimBlockedContent() {
        let model = AppModel(demo: true)
        #expect(model.message("papertrail-82")?.remoteResources.count == 2)
        #expect(model.message("keystone-receipt")?.remoteResources.isEmpty == true)
    }

    @Test func labelsToggleAndUndoable() {
        let model = AppModel(demo: true)
        model.toggleLabel("Family", on: "maya-launch")
        #expect(model.message("maya-launch")?.labels.contains("Family") == true)
        model.toggleLabel("Family", on: "maya-launch")
        #expect(model.message("maya-launch")?.labels.contains("Family") == false)
    }
}

@Suite struct DemoIntelligenceTests {
    @Test func unsupportedQuestionsAreUnavailableNotInvented() async {
        let backend = DemoLanguageModel()
        var failed = false
        do {
            for try await _ in backend.respond(to: .ask("Which vendor sent the most invoices?", context: [])) {}
        } catch is AIUnavailable {
            failed = true
        } catch {}
        #expect(failed)
    }

    @Test func proofreadFixesTheDemoDraft() async throws {
        var result = ""
        for try await partial in DemoLanguageModel().respond(to: .proofread(DemoContent.draftWithTypos)) { result = partial }
        #expect(result == DemoContent.proofread)
    }
}

@MainActor
@Suite struct LibraryModeTests {
    @Test func realAccountsAreReadOnlyAndNeverMixWithTheDemo() {
        let model = AppModel(demo: false, library: MailLibrary(inMemory: true, autoSync: false))
        #expect(model.showsWelcome)
        #expect(model.messages.isEmpty)
        #expect(!model.canModify)
        #expect(!model.canPerform(.getMail))

        model.setDemo(true)
        #expect(!model.showsWelcome)
        #expect(model.messages.count == DemoMailbox.messages(now: .now).count)
        #expect(model.library.messages.isEmpty)
    }
}

@Suite struct OAuthSignInTests {
    /// Regression: the system delivers the sign-in result off the main thread.
    @Test func completionCanRunOffTheMainThread() async throws {
        let url = try await withCheckedThrowingContinuation { continuation in
            let completion = OAuthSignIn.completion(continuation)
            DispatchQueue.global().async { completion(URL(string: "app:/cb?code=1&state=s"), nil) }
        }
        #expect(url.absoluteString == "app:/cb?code=1&state=s")
    }
}
