import Foundation
import Testing

@testable import MailSync

/// A stand-in for `pli-proton`: a shell script that plays one conversation.
func fakeHelper(_ script: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "pli-proton-\(UUID().uuidString)")
    try ("#!/bin/sh\n" + script).write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    return url
}

@Suite struct ProtonBridgeTests {
    @Test func signInWalksVerificationTwoFactorAndMailboxPassword() async throws {
        let helper = try fakeHelper("""
            read request
            echo '{"step":"verification","url":"https://verify.proton.me/?token=t"}'
            read go
            echo '{"step":"totp"}'
            read code
            case "$code" in *123456*) ;; *) echo '{"step":"error","message":"wrong code"}'; exit 1;; esac
            echo '{"step":"mailboxPassword"}'
            read mailbox
            echo '{"step":"done","bridgePassword":"bridge-secret"}'
            """)
        defer { try? FileManager.default.removeItem(at: helper) }

        var (process, step) = try await ProtonBridge.signIn(executable: helper, username: "ada", password: "pw")
        #expect(step == .verification(URL(string: "https://verify.proton.me/?token=t")!))
        step = try await ProtonBridge.answer("", to: step, on: process)
        #expect(step == .twoFactorCode)
        step = try await ProtonBridge.answer("123456", to: step, on: process)
        #expect(step == .mailboxPassword)
        step = try await ProtonBridge.answer("mailbox", to: step, on: process)
        #expect(step == .done(bridgePassword: "bridge-secret"))
        _ = process
    }

    @Test func helperErrorsSurfaceAndForeignVerificationLinksAreRefused() async throws {
        let failing = try fakeHelper("read request\necho '{\"step\":\"error\",\"message\":\"Incorrect login credentials\"}'\nexit 1\n")
        let phishing = try fakeHelper("read request\necho '{\"step\":\"verification\",\"url\":\"https://evil.example/verify\"}'\nread x\n")
        defer {
            try? FileManager.default.removeItem(at: failing)
            try? FileManager.default.removeItem(at: phishing)
        }
        await #expect(throws: ProtonBridgeError.failed("Incorrect login credentials")) {
            _ = try await ProtonBridge.signIn(executable: failing, username: "ada", password: "pw")
        }
        await #expect(throws: ProtonBridgeError.unexpected("verification")) {
            _ = try await ProtonBridge.signIn(executable: phishing, username: "ada", password: "pw")
        }
    }

    @Test func serveAnnouncesItsPortAndCertificateAndStopsWithUs() async throws {
        let fingerprint = String(repeating: "ab", count: 32)
        let helper = try fakeHelper("echo '{\"step\":\"ready\",\"port\":54321,\"fingerprint\":\"\(fingerprint)\"}'\ncat > /dev/null\n")
        defer { try? FileManager.default.removeItem(at: helper) }
        let server = try await ProtonBridge.serve(executable: helper)
        #expect(server.port == 54321 && server.fingerprint == fingerprint)
        #expect(await server.process.isRunning)
        await server.process.stop()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await !server.process.isRunning)
    }
}
