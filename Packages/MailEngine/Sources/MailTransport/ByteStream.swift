import CryptoKit
import Foundation
import Network

/// A bidirectional byte stream. The real one is TLS over Network.framework; tests script one.
public protocol ByteStream: Sendable {
    func send(_ data: Data) async throws
    /// Returns the next available bytes; empty means the peer closed the stream.
    func receive() async throws -> Data
    func close()
}

public enum TransportError: Error, Equatable, Sendable {
    case connectionFailed(String)
    /// The server certificate was not trusted. Never bypassed.
    case untrustedServer(String)
    case timedOut
    case closed
    case authenticationFailed(String)
    case protocolError(String)
    case commandFailed(String)
}

/// Implicit TLS (port 993) with the system's certificate validation. There is deliberately
/// no way to disable validation or to fall back to plaintext. The one exception is stricter,
/// not looser: a bridge on this Mac (127.0.0.1) is trusted only for the exact certificate it
/// announced, by SHA-256 fingerprint.
public final class TLSStream: ByteStream, @unchecked Sendable {
    // @unchecked: NWConnection is thread-safe; its callbacks run on `queue`.
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "Pli.TLSStream")

    public init(host: String, port: UInt16, pinnedSHA256: String? = nil) {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 20
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 60
        let tls = NWProtocolTLS.Options()
        if let pin = pinnedSHA256?.lowercased(), Self.isLoopback(host) {
            sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
                complete(Self.leafFingerprint(sec_trust_copy_ref(trust).takeRetainedValue()) == pin)
            }, DispatchQueue(label: "Pli.TLSStream.pin"))
        }
        let parameters = NWParameters(tls: tls, tcp: tcp)
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 993, using: parameters)
    }

    public func open() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let resumed = Resumed()
                connection.stateUpdateHandler = { [connection] state in
                    switch state {
                    case .ready:
                        if resumed.once() { continuation.resume() }
                    case .failed(let error), .waiting(let error):
                        guard resumed.once() else { return }
                        connection.cancel()
                        continuation.resume(throwing: Self.map(error))
                    case .cancelled:
                        if resumed.once() { continuation.resume(throwing: CancellationError()) }
                    default: break
                    }
                }
                connection.start(queue: queue)
            }
        } onCancel: { [connection] in
            connection.cancel()
        }
    }

    public func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: Self.map(error)) } else { continuation.resume() }
            })
        }
    }

    public func receive() async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, _, error in
                    if let error {
                        continuation.resume(throwing: Self.map(error))
                    } else if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }
        } onCancel: { [connection] in
            connection.cancel()
        }
    }

    public func close() { connection.cancel() }

    static func isLoopback(_ host: String) -> Bool { host == "127.0.0.1" || host == "::1" }

    static func leafFingerprint(_ trust: SecTrust) -> String? {
        guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return nil }
        return SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
    }

    static func map(_ error: NWError) -> TransportError {
        if case .tls(let status) = error {
            return .untrustedServer(SecCopyErrorMessageString(status, nil) as String? ?? "TLS error \(status)")
        }
        return .connectionFailed(error.localizedDescription)
    }
}

/// Resumes a continuation at most once across racing callbacks.
final class Resumed: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func once() -> Bool {
        lock.withLock {
            defer { done = true }
            return !done
        }
    }
}
