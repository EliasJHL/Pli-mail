import Foundation

/// Drives `pli-proton`, the helper that reaches Proton Mail through hydroxide, a third-party
/// open-source bridge. The helper talks JSON lines on stdin and stdout.
public actor ProtonBridgeProcess {
    /// One line from the helper.
    public struct Event: Decodable, Sendable, Equatable {
        public var step: String
        public var url: String?
        public var bridgePassword: String?
        public var message: String?
        public var port: Int?
        public var fingerprint: String?
    }

    private let process = Process()
    private let input = Pipe()
    private var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator

    public init(executable: URL, arguments: [String]) throws {
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        try process.run()
    }

    public func send(_ fields: [String: String]) throws {
        try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(fields) + Data("\n".utf8))
    }

    /// The next event; an `error` step from the helper is thrown.
    public func next() async throws -> Event {
        // Actors can't await a mutating call on their own property: advance a copy, then store it.
        var iterator = lines
        let next = try await iterator.next()
        lines = iterator
        guard let line = next else { throw ProtonBridgeError.stopped }
        let event = try JSONDecoder().decode(Event.self, from: Data(line.utf8))
        if event.step == "error" { throw ProtonBridgeError.failed(event.message ?? "") }
        return event
    }

    public var isRunning: Bool { process.isRunning }

    /// Closing stdin stops the helper; it never outlives Pli.
    public func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

public enum ProtonBridgeError: Error, Equatable, Sendable {
    case failed(String)
    case stopped
    case unexpected(String)
}

/// The steps of signing in to Proton, as the helper asks for them.
public enum ProtonSignInStep: Sendable, Equatable {
    case verification(URL)
    case twoFactorCode
    case mailboxPassword
    case done(bridgePassword: String)
}

public enum ProtonBridge {
    /// Starts signing in. Answer each step with `answer(_:to:)` until `.done`.
    public static func signIn(executable: URL, username: String, password: String) async throws -> (ProtonBridgeProcess, ProtonSignInStep) {
        let process = try ProtonBridgeProcess(executable: executable, arguments: ["auth"])
        do {
            try await process.send(["username": username, "password": password])
            return (process, try await step(process))
        } catch {
            await process.stop()
            throw error
        }
    }

    public static func answer(_ value: String, to step: ProtonSignInStep, on process: ProtonBridgeProcess) async throws -> ProtonSignInStep {
        do {
            switch step {
            case .verification: try await process.send(["action": "continue"])
            case .twoFactorCode: try await process.send(["code": value])
            case .mailboxPassword: try await process.send(["password": value])
            case .done: return step
            }
            return try await Self.step(process)
        } catch {
            await process.stop()
            throw error
        }
    }

    static func step(_ process: ProtonBridgeProcess) async throws -> ProtonSignInStep {
        let event = try await process.next()
        switch event.step {
        case "verification":
            guard let url = event.url.flatMap(URL.init(string:)), url.host() == "verify.proton.me" else {
                throw ProtonBridgeError.unexpected("verification")
            }
            return .verification(url)
        case "totp": return .twoFactorCode
        case "mailboxPassword": return .mailboxPassword
        case "done":
            await process.stop()
            guard let password = event.bridgePassword, !password.isEmpty else { throw ProtonBridgeError.unexpected("done") }
            return .done(bridgePassword: password)
        default: throw ProtonBridgeError.unexpected(event.step)
        }
    }

    /// Starts the local IMAP server. Keep the process alive while syncing.
    public static func serve(executable: URL) async throws -> (process: ProtonBridgeProcess, port: UInt16, fingerprint: String) {
        let process = try ProtonBridgeProcess(executable: executable, arguments: ["serve"])
        let event = try await process.next()
        guard event.step == "ready", let port = event.port.flatMap(UInt16.init(exactly:)), let fingerprint = event.fingerprint,
            fingerprint.count == 64
        else {
            await process.stop()
            throw ProtonBridgeError.unexpected(event.step)
        }
        return (process, port, fingerprint)
    }

    /// Forgets a user's stored session and local index.
    public static func logout(executable: URL, username: String) async {
        guard let process = try? ProtonBridgeProcess(executable: executable, arguments: ["logout", username]) else { return }
        _ = try? await process.next()
        await process.stop()
    }
}
