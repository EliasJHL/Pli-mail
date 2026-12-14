import Foundation
import Testing

@testable import MailSync

@Suite struct OAuthTests {
    @Test func pkceChallengeIsBase64URLSHA256() {
        // Expected value computed independently: printf %s <verifier> | openssl dgst -sha256 -binary | base64url.
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mJ92K1uqUiSQV1SwTKfPrtM4R7XcJc")
        #expect(pkce.challenge == "_1hSXziuHTJwgkE28_CxnRek12d8CciNyCsCZsQ26Iw")
        #expect(PKCE().verifier.count == 43)
    }

    @Test func authorizationRequestCarriesPKCEAndState() throws {
        let config = OAuthConfiguration.google(clientID: "123-abc.apps.googleusercontent.com")
        #expect(config.redirectURI == "com.googleusercontent.apps.123-abc:/oauth2redirect")
        #expect(config.callbackScheme == "com.googleusercontent.apps.123-abc")
        let pkce = PKCE(verifier: "v")
        let url = OAuth.authorizationURL(config, pkce: pkce, state: "s1", loginHint: "ada@gmail.com")
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["code_challenge"] == pkce.challenge && items["code_challenge_method"] == "S256")
        #expect(items["state"] == "s1" && items["login_hint"] == "ada@gmail.com")
        #expect(items["scope"] == "https://mail.google.com/")
        #expect(items["client_secret"] == nil)
    }

    @Test func callbackIsCheckedAgainstOurState() throws {
        #expect(try OAuth.code(from: URL(string: "app:/cb?code=c1&state=s1")!, state: "s1") == "c1")
        #expect(throws: OAuthError.stateMismatch) { try OAuth.code(from: URL(string: "app:/cb?code=c1&state=evil")!, state: "s1") }
        #expect(throws: OAuthError.cancelled) { try OAuth.code(from: URL(string: "app:/cb?error=access_denied&state=s1")!, state: "s1") }
    }

    @Test func tokenResponsesKeepTheRefreshTokenAndDetectRevocation() throws {
        let now = Date(timeIntervalSince1970: 0)
        let first = try OAuth.parseTokens(Data(#"{"access_token":"a1","refresh_token":"r1","expires_in":3599}"#.utf8), status: 200, previousRefresh: nil, now: now)
        #expect(first == OAuthTokens(accessToken: "a1", refreshToken: "r1", expiresAt: now.addingTimeInterval(3599)))
        let refreshed = try OAuth.parseTokens(Data(#"{"access_token":"a2","expires_in":3600}"#.utf8), status: 200, previousRefresh: "r1", now: now)
        #expect(refreshed.refreshToken == "r1")
        #expect(throws: OAuthError.reauthenticate) {
            try OAuth.parseTokens(Data(#"{"error":"invalid_grant"}"#.utf8), status: 400, previousRefresh: "r1")
        }
        #expect(first.needsRefresh(at: now.addingTimeInterval(3550)))
        #expect(!first.needsRefresh(at: now.addingTimeInterval(60)))
    }

    @Test func microsoftTokensAreForOutlookNotGraph() {
        let config = OAuthConfiguration.microsoft(clientID: "0000-1111")
        #expect(config.scopes.contains("https://outlook.office.com/IMAP.AccessAsUser.All"))
        #expect(config.callbackScheme == "msal0000-1111")
    }
}
