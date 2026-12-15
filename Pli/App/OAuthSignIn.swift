import AuthenticationServices
import MailSync

/// The browser step of OAuth: the provider's own page in the system's web authentication sheet.
/// Pli never sees the account password, only the tokens that come back.
enum OAuthSignIn {
    static func authorize(_ config: OAuthConfiguration, loginHint: String) async throws -> OAuthTokens {
        let pkce = PKCE()
        let state = UUID().uuidString
        let url = OAuth.authorizationURL(config, pkce: pkce, state: state, loginHint: loginHint)
        let anchor = Anchor()
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callback: .customScheme(config.callbackScheme), completionHandler: completion(continuation))
            session.presentationContextProvider = anchor
            session.start()
        }
        let code = try OAuth.code(from: callback, state: state)
        return try await OAuth.exchange(code: code, pkce: pkce, config: config)
    }

    /// The system calls this from a background queue, so it must not be main-actor isolated:
    /// an isolated closure there traps on the runtime's executor check.
    nonisolated static func completion(_ continuation: CheckedContinuation<URL, any Error>) -> @Sendable (URL?, (any Error)?) -> Void {
        { url, error in
            if let url {
                continuation.resume(returning: url)
            } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                continuation.resume(throwing: OAuthError.cancelled)
            } else {
                continuation.resume(throwing: error ?? OAuthError.invalidResponse)
            }
        }
    }

    private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? ASPresentationAnchor()
        }
    }
}
