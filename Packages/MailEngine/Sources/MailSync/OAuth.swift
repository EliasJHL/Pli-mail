import CryptoKit
import Foundation

/// OAuth 2.0 for native apps (RFC 8252) with PKCE (RFC 7636): no client secret, tokens kept in
/// the Keychain. The browser step lives in the app; this is the protocol around it.
public struct OAuthConfiguration: Sendable, Equatable {
    public var authorizeURL: URL
    public var tokenURL: URL
    public var clientID: String
    public var redirectURI: String
    public var scopes: [String]
    public var extraParameters: [String: String] = [:]

    /// The URL scheme the browser returns to.
    public var callbackScheme: String { String(redirectURI.prefix { $0 != ":" }) }

    /// Gmail over IMAP needs the full `mail.google.com` scope; Pli's client still only reads.
    /// Uses an iOS-type client ID, whose redirect is the reversed client ID.
    public static func google(clientID: String) -> OAuthConfiguration {
        let reversed = clientID.split(separator: ".").reversed().joined(separator: ".")
        return OAuthConfiguration(
            authorizeURL: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
            tokenURL: URL(string: "https://oauth2.googleapis.com/token")!,
            clientID: clientID, redirectURI: "\(reversed):/oauth2redirect",
            scopes: ["https://mail.google.com/"])
    }

    /// Outlook.com and Microsoft 365. The token's audience must be outlook.office.com, not Graph.
    public static func microsoft(clientID: String) -> OAuthConfiguration {
        OAuthConfiguration(
            authorizeURL: URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize")!,
            tokenURL: URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/token")!,
            clientID: clientID, redirectURI: "msal\(clientID)://auth",
            scopes: ["https://outlook.office.com/IMAP.AccessAsUser.All", "offline_access"])
    }
}

public struct OAuthTokens: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// Refresh a minute early, so a token never expires mid-sync.
    public func needsRefresh(at now: Date = .now) -> Bool { now.addingTimeInterval(60) >= expiresAt }
}

public struct PKCE: Sendable {
    public let verifier: String
    public let challenge: String

    public init(verifier: String = PKCE.randomVerifier()) {
        self.verifier = verifier
        challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded
    }

    public static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncoded
    }
}

public enum OAuthError: Error, Equatable, Sendable {
    case cancelled
    case stateMismatch
    case denied(String)
    case invalidResponse
    /// The refresh token was revoked or expired: the user must sign in again.
    case reauthenticate
}

public enum OAuth {
    public static func authorizationURL(_ config: OAuthConfiguration, pkce: PKCE, state: String, loginHint: String?) -> URL {
        var components = URLComponents(url: config.authorizeURL, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        if let loginHint, !loginHint.isEmpty { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        items += config.extraParameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.queryItems = items
        return components.url!
    }

    /// The code from the redirect, after checking it answers our own request.
    public static func code(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        if let error = value("error") { throw error == "access_denied" ? OAuthError.cancelled : OAuthError.denied(error) }
        guard value("state") == state else { throw OAuthError.stateMismatch }
        guard let code = value("code") else { throw OAuthError.invalidResponse }
        return code
    }

    public static func exchange(code: String, pkce: PKCE, config: OAuthConfiguration, session: URLSession = .shared) async throws -> OAuthTokens {
        try await requestTokens(config, session: session, previousRefresh: nil, [
            "grant_type": "authorization_code", "code": code, "redirect_uri": config.redirectURI,
            "client_id": config.clientID, "code_verifier": pkce.verifier,
        ])
    }

    public static func refresh(_ tokens: OAuthTokens, config: OAuthConfiguration, session: URLSession = .shared) async throws -> OAuthTokens {
        try await requestTokens(config, session: session, previousRefresh: tokens.refreshToken, [
            "grant_type": "refresh_token", "refresh_token": tokens.refreshToken, "client_id": config.clientID,
        ])
    }

    static func requestTokens(
        _ config: OAuthConfiguration, session: URLSession, previousRefresh: String?, _ form: [String: String]
    ) async throws -> OAuthTokens {
        var request = URLRequest(url: config.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(form)
        let (data, response) = try await session.data(for: request)
        return try parseTokens(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, previousRefresh: previousRefresh)
    }

    static func parseTokens(_ data: Data, status: Int, previousRefresh: String?, now: Date = .now) throws -> OAuthTokens {
        struct Body: Decodable {
            var access_token: String?
            var refresh_token: String?
            var expires_in: Double?
            var error: String?
        }
        let body = try? JSONDecoder().decode(Body.self, from: data)
        if body?.error == "invalid_grant" { throw OAuthError.reauthenticate }
        guard status == 200, let body, let access = body.access_token,
            let refresh = body.refresh_token ?? previousRefresh  // refreshes may omit it: keep the old one
        else { throw body?.error.map(OAuthError.denied) ?? OAuthError.invalidResponse }
        return OAuthTokens(accessToken: access, refreshToken: refresh, expiresAt: now.addingTimeInterval(body.expires_in ?? 3600))
    }

    static func formBody(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(form.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }
}

extension Data {
    var base64URLEncoded: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
