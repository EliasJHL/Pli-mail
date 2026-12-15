import Foundation
import MailEngine

/// A read-only IMAP4 client. It can only issue the commands in `allowedCommands`:
/// folders are opened with EXAMINE and bodies fetched with BODY.PEEK, so nothing on the
/// server changes, not even the \Seen flag.
public actor IMAPClient {
    static let allowedCommands: Set<String> = ["CAPABILITY", "LOGIN", "AUTHENTICATE", "LIST", "EXAMINE", "UID", "LOGOUT", "NOOP", "IDLE"]
    static let allowedUIDCommands: Set<String> = ["SEARCH", "FETCH"]

    private let stream: any ByteStream
    private var timeout: Duration
    private var idleTag: String?
    private var buffer: [UInt8] = []
    private var nextTag = 1
    public private(set) var capabilities: Set<String> = []

    public init(stream: any ByteStream, timeout: Duration = .seconds(60)) {
        self.stream = stream
        self.timeout = timeout
    }

    /// Opens a TLS connection and reads the server greeting.
    public static func connect(host: String, port: UInt16 = 993) async throws -> IMAPClient {
        let stream = TLSStream(host: host, port: port)
        try await stream.open()
        let client = IMAPClient(stream: stream)
        try await client.start()
        return client
    }

    public func start() async throws {
        let greeting = try await readResponse()
        guard greeting.values.count > 1, ["OK", "PREAUTH"].contains(greeting.values[1].text?.uppercased()) else {
            stream.close()
            throw TransportError.protocolError("Unexpected greeting")
        }
        try await refreshCapabilities()
    }

    func refreshCapabilities() async throws {
        let responses = try await run("CAPABILITY")
        capabilities = Set(responses.filter { $0.values.dropFirst().first?.text?.uppercased() == "CAPABILITY" }
            .flatMap { $0.values.dropFirst(2).compactMap { $0.text?.uppercased() } })
    }

    // MARK: Commands

    public func login(username: String, password: String) async throws {
        do {
            if capabilities.contains("AUTH=PLAIN"), capabilities.contains("SASL-IR") {
                // SASL PLAIN carries any byte safely; it is the preferred path.
                let token = Data(([0] + Array(username.utf8) + [0] + Array(password.utf8))).base64EncodedString()
                _ = try await run("AUTHENTICATE PLAIN \(token)")
            } else {
                guard !capabilities.contains("LOGINDISABLED") else {
                    throw TransportError.authenticationFailed("The server does not accept password sign-in.")
                }
                _ = try await run("LOGIN \(try Self.quoted(username)) \(try Self.quoted(password))")
            }
        } catch TransportError.commandFailed(let reason) {
            throw TransportError.authenticationFailed(reason)
        }
        try await refreshCapabilities()
    }

    /// OAuth 2.0 sign-in (Gmail, Outlook) with SASL XOAUTH2. The token is never echoed in errors.
    public func login(username: String, accessToken: String) async throws {
        let token = Data("user=\(username)\u{1}auth=Bearer \(accessToken)\u{1}\u{1}".utf8).base64EncodedString()
        do {
            _ = try await run("AUTHENTICATE XOAUTH2 \(token)")
        } catch TransportError.commandFailed(let reason) {
            throw TransportError.authenticationFailed(reason)
        }
        try await refreshCapabilities()
    }

    public func listMailboxes() async throws -> [DiscoveredMailbox] {
        try await run(#"LIST "" "*""#).compactMap { response in
            let values = response.values
            guard values.count >= 5, values[1].text?.uppercased() == "LIST", let attributes = values[2].list,
                let path = values[4].text
            else { return nil }
            let flags = Set(attributes.compactMap { $0.text?.lowercased() })
            let delimiter = values[3].text
            let leaf = delimiter.flatMap { path.components(separatedBy: $0).last } ?? path
            return DiscoveredMailbox(
                path: path, name: ModifiedUTF7.decode(leaf), role: Self.role(path: path, flags: flags),
                isSelectable: flags.isDisjoint(with: ["\\noselect", "\\nonexistent"]))
        }
    }

    /// Opens a folder read-only.
    public func examine(_ path: String) async throws -> MailboxStatus {
        let responses = try await run("EXAMINE \(try Self.quoted(path))")
        var status = MailboxStatus(uidValidity: 0, uidNext: 0, exists: 0)
        for response in responses {
            if let value = response.code("UIDVALIDITY").flatMap({ Int64($0) }) { status.uidValidity = value }
            if let value = response.code("UIDNEXT").flatMap({ Int64($0) }) { status.uidNext = value }
            if response.values.count >= 3, response.values[2].text?.uppercased() == "EXISTS", let count = response.values[1].number {
                status.exists = Int(count)
            }
        }
        guard status.uidValidity != 0 else { throw TransportError.protocolError("Missing UIDVALIDITY") }
        return status
    }

    /// UIDs from `uid` upwards, ascending.
    public func searchUIDs(from uid: Int64) async throws -> [Int64] {
        let responses = try await run("UID SEARCH UID \(max(1, uid)):*")
        return responses.filter { $0.values.dropFirst().first?.text?.uppercased() == "SEARCH" }
            .flatMap { $0.values.dropFirst(2).compactMap(\.number) }
            .filter { $0 >= uid }
            .sorted()
    }

    public func fetchMessages(uids: [Int64]) async throws -> [IncomingMessage] {
        guard !uids.isEmpty else { return [] }
        let responses = try await run("UID FETCH \(Self.sequenceSet(uids)) (UID FLAGS RFC822.SIZE INTERNALDATE BODY.PEEK[])")
        return responses.compactMap { response in
            guard let items = Self.fetchItems(response), let uid = items["UID"]?.number, let raw = items["BODY[]"]?.data else { return nil }
            let flags = Self.flags(items["FLAGS"])
            return IncomingMessage(
                uid: uid, isSeen: flags.seen, isFlagged: flags.flagged, size: Int(items["RFC822.SIZE"]?.number ?? Int64(raw.count)),
                internalDate: items["INTERNALDATE"]?.text.flatMap(Self.internalDate), parsed: MIMEParser.parse(raw))
        }
    }

    public func fetchFlags(from: Int64, to: Int64) async throws -> [Int64: MessageFlags] {
        guard from <= to else { return [:] }
        var result: [Int64: MessageFlags] = [:]
        for response in try await run("UID FETCH \(from):\(to) (UID FLAGS)") {
            guard let items = Self.fetchItems(response), let uid = items["UID"]?.number, uid >= from, uid <= to else { continue }
            result[uid] = Self.flags(items["FLAGS"])
        }
        return result
    }

    /// Waits in IDLE (RFC 2177) until the server announces new mail in the open folder, or until
    /// `duration` passes. Returns whether mail arrived. Servers drop idle clients after about
    /// 30 minutes, so callers loop with a shorter duration.
    public func idle(for duration: Duration) async throws -> Bool {
        guard capabilities.contains("IDLE") else { throw TransportError.protocolError("The server can't notify new mail") }
        let tag = "P\(nextTag)"
        nextTag += 1
        let saved = timeout
        timeout = duration + .seconds(60)
        defer { timeout = saved }

        try await stream.send(Data("\(tag) IDLE\r\n".utf8))
        idleTag = tag
        let stopper = Task { [weak self] in
            try await Task.sleep(for: duration)
            try await self?.endIdle()
        }
        defer { stopper.cancel() }

        var arrived = false
        while true {
            let response = try await readResponse()
            switch response.tag {
            case "+":
                continue  // idling
            case "*":
                if response.values.dropFirst().first?.text?.uppercased() == "BYE" {
                    stream.close()
                    throw TransportError.closed
                }
                if response.values.count >= 3, response.values[2].text?.uppercased() == "EXISTS" {
                    arrived = true
                    try await endIdle()
                }
            case tag:
                guard response.values.dropFirst().first?.text?.uppercased() == "OK" else {
                    throw TransportError.commandFailed(response.values.dropFirst(2).compactMap(\.text).joined(separator: " "))
                }
                return arrived
            default:
                continue
            }
        }
    }

    /// Leaves IDLE once; the server then completes the command.
    private func endIdle() async throws {
        guard idleTag != nil else { return }
        idleTag = nil
        try await stream.send(Data("DONE\r\n".utf8))
    }

    public func logout() async {
        _ = try? await run("LOGOUT")
        stream.close()
    }

    // MARK: Protocol

    /// Sends one command and collects untagged responses until its tagged completion.
    func run(_ command: String) async throws -> [IMAPResponse] {
        let words = command.split(separator: " ").map { $0.uppercased() }
        guard let verb = words.first, Self.allowedCommands.contains(verb),
            verb != "UID" || (words.count > 1 && Self.allowedUIDCommands.contains(words[1])),
            !command.uppercased().contains("BODY[")  // only BODY.PEEK[] may fetch content
        else { throw TransportError.protocolError("Command not allowed in read-only mode") }

        let tag = "P\(nextTag)"
        nextTag += 1
        try await stream.send(Data("\(tag) \(command)\r\n".utf8))
        var untagged: [IMAPResponse] = []
        while true {
            let response = try await readResponse()
            switch response.tag {
            case "*":
                if response.values.dropFirst().first?.text?.uppercased() == "BYE", verb != "LOGOUT" {
                    stream.close()
                    throw TransportError.closed
                }
                untagged.append(response)
            case "+":
                // We never send literals; cancel whatever the server is asking for.
                try await stream.send(Data("*\r\n".utf8))
            case tag:
                let status = response.values.dropFirst().first?.text?.uppercased()
                guard status == "OK" else {
                    // Server text only: the command, which may carry credentials, is never echoed.
                    let reason = response.values.dropFirst(2).compactMap(\.text).joined(separator: " ")
                    throw TransportError.commandFailed(reason)
                }
                untagged.append(response)
                return untagged
            default:
                continue
            }
        }
    }

    /// Reads one response line and the literals it announces.
    private func readResponse() async throws -> IMAPResponse {
        var bytes: [UInt8] = []
        while true {
            let line = try await readLine()
            bytes += line
            guard let count = Self.trailingLiteral(line) else { return IMAPResponse(bytes) }
            bytes += [0x0D, 0x0A]
            bytes += try await read(count)
        }
    }

    private func readLine() async throws -> [UInt8] {
        var searchFrom = 0
        while true {
            if let end = buffer[searchFrom...].firstRange(of: [0x0D, 0x0A]) {
                let line = Array(buffer[..<end.lowerBound])
                buffer.removeFirst(end.upperBound)
                return line
            }
            searchFrom = max(0, buffer.count - 1)
            try await fill()
        }
    }

    private func read(_ count: Int) async throws -> [UInt8] {
        while buffer.count < count { try await fill() }
        let bytes = Array(buffer[..<count])
        buffer.removeFirst(count)
        return bytes
    }

    private func fill() async throws {
        let stream = stream
        let chunk = try await Self.withTimeout(timeout) { try await stream.receive() }
        guard !chunk.isEmpty else { throw TransportError.closed }
        buffer += chunk
    }

    static func withTimeout<T: Sendable>(_ duration: Duration, _ body: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await body() }
            group.addTask {
                try await Task.sleep(for: duration)
                throw TransportError.timedOut
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    // MARK: Helpers

    static func trailingLiteral(_ line: [UInt8]) -> Int? {
        guard line.last == 0x7D, let open = line.lastIndex(of: 0x7B) else { return nil }
        return Int(String(decoding: line[(open + 1)..<(line.count - 1)].filter { $0 != 0x2B }, as: UTF8.self))
    }

    /// `* n FETCH (KEY value KEY value…)` as a dictionary.
    static func fetchItems(_ response: IMAPResponse) -> [String: IMAPValue]? {
        let values = response.values
        guard values.count >= 4, values[2].text?.uppercased() == "FETCH", let items = values[3].list else { return nil }
        var result: [String: IMAPValue] = [:]
        var index = 0
        while index + 1 < items.count {
            if let key = items[index].text?.uppercased() { result[key] = items[index + 1] }
            index += 2
        }
        return result
    }

    static func flags(_ value: IMAPValue?) -> MessageFlags {
        let flags = Set(value?.list?.compactMap { $0.text?.lowercased() } ?? [])
        return MessageFlags(seen: flags.contains("\\seen"), flagged: flags.contains("\\flagged"))
    }

    static func role(path: String, flags: Set<String>) -> MailboxRole? {
        if path.uppercased() == "INBOX" { return .inbox }
        let byFlag: [String: MailboxRole] = [
            "\\sent": .sent, "\\drafts": .drafts, "\\junk": .junk, "\\trash": .trash,
            "\\archive": .archive, "\\all": .all, "\\flagged": .flagged,
        ]
        if let role = flags.lazy.compactMap({ byFlag[$0] }).first { return role }
        // Servers without SPECIAL-USE: well-known names.
        let byName: [String: MailboxRole] = [
            "sent": .sent, "sent messages": .sent, "sent items": .sent, "sent mail": .sent,
            "drafts": .drafts, "junk": .junk, "spam": .junk, "junk e-mail": .junk,
            "trash": .trash, "deleted messages": .trash, "deleted items": .trash, "archive": .archive,
        ]
        return byName[path.split(separator: "/").last.map { $0.lowercased() } ?? ""]
    }

    static func quoted(_ text: String) throws -> String {
        guard !text.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) else {
            throw TransportError.protocolError("Line breaks are not allowed here")
        }
        return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// `1,2,3,7,9,10` → `1:3,7,9:10`.
    static func sequenceSet(_ uids: [Int64]) -> String {
        var ranges: [String] = []
        let sorted = uids.sorted()
        var start = sorted[0]
        var previous = start
        for uid in sorted.dropFirst() + [Int64.min] {
            if uid == previous + 1 {
                previous = uid
                continue
            }
            ranges.append(start == previous ? "\(start)" : "\(start):\(previous)")
            start = uid
            previous = uid
        }
        return ranges.joined(separator: ",")
    }

    static func internalDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}
