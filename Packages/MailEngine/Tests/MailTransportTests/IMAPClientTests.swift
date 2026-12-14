import Foundation
import MailEngine
import Testing

@testable import MailTransport

/// Plays a server: answers each command with a canned reply, delivered in small chunks
/// to exercise reassembly of lines and literals.
actor ScriptedServer: ByteStream {
    private var replies: [String: String]
    private var outgoing: [UInt8]
    private(set) var commands: [String] = []

    init(greeting: String = "* OK IMAP ready", capabilities: String = "IMAP4rev1 AUTH=PLAIN SASL-IR", replies: [String: String]) {
        self.replies = replies.merging(["CAPABILITY": "* CAPABILITY \(capabilities)\r\nTAG OK done"]) { a, _ in a }
        outgoing = Array("\(greeting)\r\n".utf8)
    }

    private var lastTag = ""

    func send(_ data: Data) async throws {
        let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        // A bare "*" answers a challenge: it continues the last tagged command.
        let parts = line == "*" ? [lastTag, "*"] : line.split(separator: " ", maxSplits: 1).map(String.init)
        lastTag = parts[0]
        commands.append(parts[1])
        let verb = replies.keys.filter { parts[1].hasPrefix($0) }.max { $0.count < $1.count }
        let reply = verb.flatMap { replies[$0] } ?? "TAG BAD unknown"
        outgoing += Array((reply.replacingOccurrences(of: "TAG", with: parts[0]) + "\r\n").utf8)
    }

    func receive() async throws -> Data {
        guard !outgoing.isEmpty else { return Data() }
        let chunk = outgoing.prefix(7)
        outgoing.removeFirst(chunk.count)
        return Data(chunk)
    }

    nonisolated func close() {}
}

let rawMessage = "Message-ID: <a@x>\r\nSubject: Hi\r\nFrom: Ada <ada@example.com>\r\n\r\nHello there\r\n"

@Suite struct IMAPClientTests {
    func client(_ server: ScriptedServer) async throws -> IMAPClient {
        let client = IMAPClient(stream: server, timeout: .seconds(5))
        try await client.start()
        return client
    }

    @Test func signsInWithSASLPlainWhenAvailable() async throws {
        let server = ScriptedServer(replies: ["AUTHENTICATE": "TAG OK welcome"])
        try await client(server).login(username: "ada", password: "p\"w")
        let sent = await server.commands
        #expect(sent.contains("AUTHENTICATE PLAIN " + Data("\0ada\0p\"w".utf8).base64EncodedString()))
    }

    @Test func signsInWithAnOAuthTokenAndCancelsOnRejection() async throws {
        let server = ScriptedServer(replies: ["AUTHENTICATE XOAUTH2": "TAG OK welcome"])
        try await client(server).login(username: "ada@gmail.com", accessToken: "ya29.token")
        let expected = Data("user=ada@gmail.com\u{1}auth=Bearer ya29.token\u{1}\u{1}".utf8).base64EncodedString()
        #expect(await server.commands.contains("AUTHENTICATE XOAUTH2 \(expected)"))

        // A rejected token comes back as a challenge; the client cancels and reports a sign-in failure.
        let rejecting = ScriptedServer(replies: ["AUTHENTICATE XOAUTH2": "+ eyJzdGF0dXMiOiI0MDEifQ==", "*": "TAG NO Invalid credentials"])
        await #expect(throws: TransportError.authenticationFailed("Invalid credentials")) {
            try await client(rejecting).login(username: "ada@gmail.com", accessToken: "expired")
        }
    }

    @Test func fallsBackToQuotedLogin() async throws {
        let server = ScriptedServer(capabilities: "IMAP4rev1", replies: ["LOGIN": "TAG OK welcome"])
        try await client(server).login(username: "ada", password: #"a"b\c"#)
        #expect(await server.commands.contains(#"LOGIN "ada" "a\"b\\c""#))
    }

    @Test func rejectedSignInIsAnAuthenticationFailureWithoutTheSecret() async throws {
        let server = ScriptedServer(replies: ["AUTHENTICATE": "TAG NO [AUTHENTICATIONFAILED] Invalid credentials"])
        await #expect(throws: TransportError.authenticationFailed("[AUTHENTICATIONFAILED] Invalid credentials")) {
            try await client(server).login(username: "ada", password: "secret")
        }
    }

    @Test func listsFoldersWithRolesAndDecodedNames() async throws {
        let server = ScriptedServer(replies: ["LIST": """
            * LIST (\\HasNoChildren) "/" "INBOX"\r
            * LIST (\\HasNoChildren \\Sent) "/" "Sent Messages"\r
            * LIST (\\Noselect \\HasChildren) "/" "[Gmail]"\r
            * LIST (\\HasNoChildren) "/" "Projets/Envoy&AOk-s"\r
            * LIST (\\HasNoChildren) "/" {5}\r
            Trash\r
            TAG OK done
            """])
        let folders = try await client(server).listMailboxes()
        #expect(folders.map(\.role) == [.inbox, .sent, nil, nil, .trash])
        #expect(folders[2].isSelectable == false)
        #expect(folders[3].name == "Envoyés")
        #expect(folders[3].path == "Projets/Envoy&AOk-s")
    }

    @Test func examinesReadOnlyAndFetchesWithPeek() async throws {
        let literal = rawMessage.utf8.count
        let server = ScriptedServer(replies: [
            "EXAMINE": "* 3 EXISTS\r\n* OK [UIDVALIDITY 42] valid\r\n* OK [UIDNEXT 11] next\r\nTAG OK [READ-ONLY] done",
            "UID SEARCH": "* SEARCH 4 9 10\r\nTAG OK done",
            "UID FETCH 9:10 (UID FLAGS RFC822": """
                * 1 FETCH (UID 9 FLAGS (\\Seen) RFC822.SIZE \(literal) INTERNALDATE " 7-Jul-2026 02:44:25 -0700" BODY[] {\(literal)}\r
                \(rawMessage))\r
                * 2 FETCH (FLAGS (\\Seen))\r
                TAG OK done
                """,
        ])
        let client = try await client(server)
        let status = try await client.examine("INBOX")
        #expect(status == MailboxStatus(uidValidity: 42, uidNext: 11, exists: 3))
        #expect(try await client.searchUIDs(from: 5) == [9, 10])
        let messages = try await client.fetchMessages(uids: [9, 10])
        #expect(messages.count == 1)
        #expect(messages[0].uid == 9 && messages[0].isSeen)
        #expect(messages[0].parsed.subject == "Hi")
        #expect(messages[0].parsed.textBody == "Hello there\r\n")
        #expect(messages[0].internalDate != nil)

        let sent = await server.commands
        #expect(sent.contains { $0.hasPrefix("EXAMINE") })
        #expect(!sent.contains { $0.hasPrefix("SELECT") })
        #expect(sent.contains { $0.contains("BODY.PEEK[]") })
    }

    @Test func refusesEveryCommandThatCouldChangeTheMailbox() async throws {
        let client = try await client(ScriptedServer(replies: [:]))
        for command in ["SELECT INBOX", "STORE 1 +FLAGS (\\Seen)", "UID STORE 1 +FLAGS (\\Deleted)", "EXPUNGE", "UID MOVE 1 Trash",
                        "COPY 1 Trash", "APPEND INBOX {3}", "DELETE Foo", "UID FETCH 1 (BODY[])"]
        {
            await #expect(throws: TransportError.protocolError("Command not allowed in read-only mode")) {
                _ = try await client.run(command)
            }
        }
    }

    @Test func unexpectedDisconnectSurfacesAsClosed() async throws {
        let client = try await client(ScriptedServer(replies: ["EXAMINE": "* BYE going away"]))
        await #expect(throws: TransportError.closed) { _ = try await client.examine("INBOX") }
    }

    @Test func rejectsLineBreaksInQuotedArguments() {
        #expect(throws: TransportError.self) { try IMAPClient.quoted("a\r\nA1 DELETE INBOX") }
    }

    @Test func compressesUIDSets() {
        #expect(IMAPClient.sequenceSet([10, 1, 2, 3, 7, 9]) == "1:3,7,9:10")
    }

    /// Opt-in: `PLI_NETWORK_TESTS=1 swift test`. Contacts a public server for its greeting and
    /// capabilities only: no account, no sign-in.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLI_NETWORK_TESTS"] == "1"))
    func realServerGreetingOverValidatedTLS() async throws {
        let client = try await IMAPClient.connect(host: "imap.fastmail.com")
        #expect(await client.capabilities.contains("IMAP4REV1"))
        await client.logout()
    }

    /// Opt-in: a self-signed server on PLI_UNTRUSTED_TLS_PORT whose certificate has PLI_PINNED_SHA256.
    /// Pinning accepts exactly that certificate on 127.0.0.1, and nothing else.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLI_PINNED_SHA256"] != nil))
    func pinnedLoopbackCertificateIsTheOnlyOneAccepted() async throws {
        let environment = ProcessInfo.processInfo.environment
        let port = UInt16(environment["PLI_UNTRUSTED_TLS_PORT"]!)!
        let pin = environment["PLI_PINNED_SHA256"]!
        let client = try await IMAPClient.connect(host: "127.0.0.1", port: port, pinnedSHA256: pin)
        await client.logout()
        await #expect(throws: TransportError.self) {
            _ = try await IMAPClient.connect(host: "127.0.0.1", port: port, pinnedSHA256: String(repeating: "0", count: 64))
        }
        // A pin never applies off this Mac: "localhost" falls back to normal validation and is refused.
        await #expect(throws: TransportError.self) {
            _ = try await IMAPClient.connect(host: "localhost", port: port, pinnedSHA256: pin)
        }
    }

    /// Opt-in: needs `openssl s_server` with a self-signed certificate on port 9993 (see docs).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLI_UNTRUSTED_TLS_PORT"] != nil))
    func refusesAnUntrustedCertificate() async throws {
        let port = UInt16(ProcessInfo.processInfo.environment["PLI_UNTRUSTED_TLS_PORT"]!)!
        await #expect {
            _ = try await IMAPClient.connect(host: "localhost", port: port)
        } throws: { error in
            if case TransportError.untrustedServer = error { return true }
            return false
        }
    }
}
