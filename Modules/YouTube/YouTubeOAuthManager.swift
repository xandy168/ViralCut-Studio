import Foundation
import AuthenticationServices
import CryptoKit
import AppKit
import ViralCutCore

/// Handles Google OAuth 2.0 with PKCE using ASWebAuthenticationSession (macOS sandbox-safe).
@MainActor
public final class YouTubeOAuthManager: NSObject, ASWebAuthenticationPresentationContextProviding {
    public static let redirectURI = "com.ymlego.viralcut:/oauth2redirect"
    public static let scopes = [
        "https://www.googleapis.com/auth/youtube.upload",
        "https://www.googleapis.com/auth/youtube.readonly"
    ]

    private let keychain: KeychainStore
    private var authSession: ASWebAuthenticationSession?

    public init(keychain: KeychainStore = .shared) {
        self.keychain = keychain
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? NSWindow()
    }

    public func signIn() async throws {
        guard let clientID = try await keychain.load(for: .youtubeOAuthClientID), !clientID.isEmpty else {
            throw ViralCutError.missingCredential("Google OAuth Client ID")
        }

        let codeVerifier = Self.generateCodeVerifier()
        let codeChallenge = Self.codeChallenge(for: codeVerifier)
        let state = UUID().uuidString

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authURL = components.url else {
            throw ViralCutError.invalidInput("無法建立 Google OAuth 授權網址")
        }

        let callbackURL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: "com.ymlego.viralcut"
            ) { url, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: ViralCutError.invalidInput("未收到 OAuth 回呼 URL"))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }

        guard let callbackItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems else {
            throw ViralCutError.invalidInput("無效的 OAuth 回呼參數")
        }
        guard callbackItems.first(where: { $0.name == "state" })?.value == state else {
            throw ViralCutError.invalidInput("OAuth state 驗證失敗")
        }
        guard let code = callbackItems.first(where: { $0.name == "code" })?.value else {
            let oauthError = callbackItems.first(where: { $0.name == "error" })?.value ?? "unknown"
            throw ViralCutError.invalidInput("Google OAuth 授權失敗：\(oauthError)")
        }

        try await exchangeCodeForToken(code: code, clientID: clientID, codeVerifier: codeVerifier)
    }

    public func signOut() async throws {
        try await keychain.delete(for: .youtubeOAuthAccessToken)
        try await keychain.delete(for: .youtubeOAuthRefreshToken)
    }

    public func validAccessToken() async throws -> String {
        if let token = try await keychain.load(for: .youtubeOAuthAccessToken), !token.isEmpty {
            return token
        }
        if let refreshed = try await refreshAccessToken() {
            return refreshed
        }
        throw ViralCutError.missingCredential("YouTube OAuth 登入憑證（請先至發布中心連接頻道）")
    }

    public func refreshAccessToken() async throws -> String? {
        guard let clientID = try await keychain.load(for: .youtubeOAuthClientID),
              let refreshToken = try await keychain.load(for: .youtubeOAuthRefreshToken) else {
            return nil
        }
        let body = [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
        let response = try await postTokenRequest(parameters: body)
        try await keychain.save(response.access_token, for: .youtubeOAuthAccessToken)
        return response.access_token
    }

    private func exchangeCodeForToken(code: String, clientID: String, codeVerifier: String) async throws {
        let body = [
            "client_id": clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": Self.redirectURI
        ]
        let response = try await postTokenRequest(parameters: body)
        try await keychain.save(response.access_token, for: .youtubeOAuthAccessToken)
        if let refresh = response.refresh_token {
            try await keychain.save(refresh, for: .youtubeOAuthRefreshToken)
        }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }

    private func postTokenRequest(parameters: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = comps.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "Token 交換失敗"
            throw ViralCutError.httpError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0, message: msg)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    public static func generateCodeVerifier() -> String {
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func codeChallenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
