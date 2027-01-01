//
//  AuthService.swift
//  MyLife
//
//  Signs in with Auth0 (Authorization Code + PKCE in the system browser), keeps
//  the refresh token in the Keychain and the access token in memory. One shared
//  instance, so the app and the App Intent (which runs in the app's process)
//  never refresh with the same rotating token at once.
//

import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import UIKit

@Observable
final class AuthService: NSObject {
    static let shared = AuthService()

    enum State: Equatable { case signedOut, signingIn, signedIn }

    private(set) var state: State = .signedOut
    var lastError: String?

    private var accessToken: String?
    private var accessExpiry: Date = .distantPast
    private var refreshing: Task<String, Error>?
    private var session: ASWebAuthenticationSession?

    private static let refreshKey = "refreshToken"

    override private init() {
        super.init()
        if Keychain.get(Self.refreshKey) != nil { state = .signedIn }
    }

    // MARK: Sign in

    func signIn() async {
        lastError = nil
        state = .signingIn
        do {
            let (code, verifier) = try await authorizationCode()
            try await token([
                "grant_type": "authorization_code",
                "client_id": AppConfig.auth0ClientId,
                "code": code,
                "code_verifier": verifier,
                "redirect_uri": AppConfig.callbackURL.absoluteString,
            ])
            state = .signedIn
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            state = .signedOut
        } catch {
            lastError = error.localizedDescription
            state = .signedOut
        }
    }

    private func authorizationCode() async throws -> (code: String, verifier: String) {
        let verifier = Self.randomURLSafe(32)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let stateParam = Self.randomURLSafe(16)
        var c = URLComponents(string: "https://\(AppConfig.auth0Domain)/authorize")!
        c.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: AppConfig.auth0ClientId),
            .init(name: "redirect_uri", value: AppConfig.callbackURL.absoluteString),
            .init(name: "audience", value: AppConfig.auth0Audience),
            .init(name: "scope", value: "openid profile email offline_access"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: stateParam),
        ]
        let callback = try await openBrowser(c.url!)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = items.first(where: { $0.name == "error" })?.value {
            let desc = items.first(where: { $0.name == "error_description" })?.value
            throw AuthError.message(desc ?? err)
        }
        guard items.first(where: { $0.name == "state" })?.value == stateParam,
              let code = items.first(where: { $0.name == "code" })?.value
        else { throw AuthError.message(tr("Sign-in didn't complete.")) }
        return (code, verifier)
    }

    /// Clears the tokens here and the Auth0 session cookie in the browser.
    func signOut() async {
        Keychain.set(nil, for: Self.refreshKey)
        SharedAuthToken.clear()
        accessToken = nil
        accessExpiry = .distantPast
        state = .signedOut
        var c = URLComponents(string: "https://\(AppConfig.auth0Domain)/v2/logout")!
        c.queryItems = [
            .init(name: "client_id", value: AppConfig.auth0ClientId),
            .init(name: "returnTo", value: AppConfig.callbackURL.absoluteString),
        ]
        _ = try? await openBrowser(c.url!)
    }

    // MARK: Tokens

    /// A valid access token, refreshed when it's about to expire.
    func validAccessToken() async throws -> String {
        if let t = accessToken, accessExpiry > Date().addingTimeInterval(60) { return t }
        if let running = refreshing { return try await running.value }
        let task = Task { () throws -> String in
            defer { refreshing = nil }
            guard let rt = Keychain.get(Self.refreshKey) else { throw AuthError.signedOut }
            try await token(["grant_type": "refresh_token", "client_id": AppConfig.auth0ClientId, "refresh_token": rt])
            guard let t = accessToken else { throw AuthError.signedOut }
            return t
        }
        refreshing = task
        return try await task.value
    }

    /// The API said 401: forget the access token so the next call refreshes it.
    func invalidateAccessToken() {
        accessToken = nil
        accessExpiry = .distantPast
    }

    private func token(_ form: [String: String]) async throws {
        var req = URLRequest(url: URL(string: "https://\(AppConfig.auth0Domain)/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = form.map { "\($0.key)=\(Self.formEncode($0.value))" }.joined(separator: "&").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let at = body["access_token"] as? String else {
            if (body["error"] as? String) == "invalid_grant" {
                // Refresh token revoked or expired: back to the sign-in screen.
                Keychain.set(nil, for: Self.refreshKey)
                SharedAuthToken.clear()
                state = .signedOut
                throw AuthError.signedOut
            }
            throw AuthError.message((body["error_description"] as? String) ?? tr("Couldn't get a token from Auth0."))
        }
        accessToken = at
        accessExpiry = Date().addingTimeInterval(TimeInterval((body["expires_in"] as? Int) ?? 3600))
        // Widgets send habit taps to the server with it (they never refresh it).
        SharedAuthToken.save(at, expiry: accessExpiry)
        // With rotation, every refresh returns a new refresh token.
        if let rt = body["refresh_token"] as? String { Keychain.set(rt, for: Self.refreshKey) }
    }

    // MARK: Browser

    private func openBrowser(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callback: .customScheme(AppConfig.callbackScheme)) { url, error in
                if let url { cont.resume(returning: url) } else { cont.resume(throwing: error ?? AuthError.message(tr("Sign-in didn't complete."))) }
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            session = s
            if !s.start() { cont.resume(throwing: AuthError.message(tr("Couldn't open the sign-in page."))) }
        }
    }

    // MARK: Helpers

    private static func randomURLSafe(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return base64URL(data)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

extension AuthService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor(windowScene: scenes.first!)
    }
}

enum AuthError: LocalizedError {
    case signedOut
    case message(String)

    var errorDescription: String? {
        switch self {
        case .signedOut: tr("You're signed out of Dawn. Open the app and sign in.")
        case .message(let m): m
        }
    }
}
