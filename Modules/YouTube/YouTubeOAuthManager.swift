import Foundation
import CryptoKit
import Network
import AppKit
import os
import ViralCutCore

/// Handles Google OAuth 2.0 for "Desktop app" clients using the officially recommended
/// loopback IP redirect (`http://127.0.0.1:<port>/oauth2redirect`) + PKCE (S256).
/// Opens the user's default system browser via `NSWorkspace` and receives the code on
/// a temporary local-only `NWListener`, storing tokens in macOS Keychain.
@MainActor
public final class YouTubeOAuthManager {
    public static let callbackPath = "/oauth2redirect"
    public static let scopes = [
        "https://www.googleapis.com/auth/youtube.upload",
        "https://www.googleapis.com/auth/youtube.readonly"
    ]

    private let keychain: KeychainStore
    private var activeListener: NWListener?

    public init(keychain: KeychainStore = .shared) {
        self.keychain = keychain
    }

    public func signIn() async throws {
        guard let clientID = try await keychain.load(for: .youtubeOAuthClientID), !clientID.isEmpty else {
            throw ViralCutError.missingCredential("Google OAuth Client ID (Desktop app)")
        }
        let clientSecret = try await keychain.load(for: .youtubeOAuthClientSecret)

        let codeVerifier = Self.generateCodeVerifier()
        let codeChallenge = Self.codeChallenge(for: codeVerifier)
        let state = UUID().uuidString

        let (listener, port) = try await startLoopbackListener()
        self.activeListener = listener
        defer {
            listener.cancel()
            if self.activeListener === listener {
                self.activeListener = nil
            }
        }

        let redirectURI = "http://127.0.0.1:\(port)\(Self.callbackPath)"
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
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

        let callbackCode = try await waitForCallbackCode(
            listener: listener,
            expectedState: state,
            authURL: authURL
        )

        try await exchangeCodeForToken(
            code: callbackCode,
            clientID: clientID,
            clientSecret: clientSecret,
            codeVerifier: codeVerifier,
            redirectURI: redirectURI
        )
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
        var body = [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
        if let secret = try await keychain.load(for: .youtubeOAuthClientSecret), !secret.isEmpty {
            body["client_secret"] = secret
        }
        let response = try await postTokenRequest(parameters: body)
        try await keychain.save(response.access_token, for: .youtubeOAuthAccessToken)
        return response.access_token
    }

    // MARK: - Loopback HTTP Listener

    private func startLoopbackListener() async throws -> (NWListener, UInt16) {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        nonisolated(unsafe) let listenerRef = listener
        let resumed = OSAllocatedUnfairLock(initialState: false)

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listenerRef.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let shouldResume = resumed.withLock { flag -> Bool in
                        if flag { return false }
                        flag = true
                        return true
                    }
                    guard shouldResume else { return }
                    if let p = listenerRef.port?.rawValue {
                        continuation.resume(returning: p)
                    } else {
                        continuation.resume(throwing: ViralCutError.invalidInput("無法取得本機 OAuth 迴路連接埠"))
                    }
                case .failed(let error):
                    let shouldResume = resumed.withLock { flag -> Bool in
                        if flag { return false }
                        flag = true
                        return true
                    }
                    guard shouldResume else { return }
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: DispatchQueue(label: "com.ymlego.viralcut.oauth.loopback"))
        }
        return (listener, port)
    }

    private func waitForCallbackCode(
        listener: NWListener,
        expectedState: String,
        authURL: URL
    ) async throws -> String {
        let resumed = OSAllocatedUnfairLock(initialState: false)

        return try await withCheckedThrowingContinuation { continuation in
            let finish: @Sendable (Result<String, Error>) -> Void = { result in
                let shouldResume = resumed.withLock { flag -> Bool in
                    if flag { return false }
                    flag = true
                    return true
                }
                guard shouldResume else { return }
                continuation.resume(with: result)
            }

            listener.newConnectionHandler = { connection in
                connection.start(queue: DispatchQueue(label: "com.ymlego.viralcut.oauth.conn"))
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, error in
                    if let error {
                        connection.cancel()
                        finish(.failure(error))
                        return
                    }
                    guard let data, let requestText = String(data: data, encoding: .utf8) else {
                        connection.cancel()
                        return
                    }

                    switch Self.parseCallbackRequest(requestText, expectedState: expectedState) {
                    case .ignored:
                        let noContent = "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n"
                        connection.send(content: Data(noContent.utf8), completion: .contentProcessed { _ in
                            connection.cancel()
                        })
                    case .code(let code):
                        let html = Self.htmlResponse(
                            title: "授權成功",
                            message: "ViralCut Studio 已收到 Google OAuth 授權，您可以關閉此分頁並返回 App。"
                        )
                        connection.send(content: Data(html.utf8), completion: .contentProcessed { _ in
                            connection.cancel()
                            finish(.success(code))
                        })
                    case .failure(let message):
                        let html = Self.htmlResponse(title: "授權失敗", message: message)
                        connection.send(content: Data(html.utf8), completion: .contentProcessed { _ in
                            connection.cancel()
                            finish(.failure(ViralCutError.invalidInput(message)))
                        })
                    }
                }
            }

            // Timeout after 3 minutes so the listener never hangs indefinitely
            DispatchQueue.global().asyncAfter(deadline: .now() + 180) {
                finish(.failure(ViralCutError.invalidInput("Google OAuth 授權逾時（3 分鐘），請重試。")))
            }

            NSWorkspace.shared.open(authURL)
        }
    }

    public enum CallbackParseResult: Sendable, Equatable {
        case code(String)
        case ignored
        case failure(String)
    }

    /// Parses the HTTP request line sent by Google's loopback redirect.
    public static func parseCallbackRequest(_ rawHTTP: String, expectedState: String) -> CallbackParseResult {
        guard let firstLine = rawHTTP.split(whereSeparator: \.isNewline).first else {
            return .ignored
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            return .ignored
        }
        let target = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(target)"),
              comps.path == callbackPath else {
            return .ignored
        }
        let items = comps.queryItems ?? []
        if let oauthError = items.first(where: { $0.name == "error" })?.value {
            return .failure("Google OAuth 授權失敗：\(oauthError)")
        }
        guard items.first(where: { $0.name == "state" })?.value == expectedState else {
            return .failure("OAuth state 驗證失敗")
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            return .failure("未收到 OAuth authorization code")
        }
        return .code(code)
    }

    private static func htmlResponse(title: String, message: String) -> String {
        let body = """
        <!DOCTYPE html>
        <html lang="zh-Hant">
        <head><meta charset="utf-8"><title>\(title) - ViralCut Studio</title>
        <style>body{font-family:-apple-system,sans-serif;background:#0b0b14;color:#f5f3ff;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
        .card{background:#171226;border:1px solid rgba(139,92,246,.45);border-radius:16px;padding:32px 36px;max-width:440px;text-align:center}
        h1{margin:0 0 12px;font-size:22px;color:#f97316}p{color:#c4b5fd;line-height:1.6}</style></head>
        <body><div class="card"><h1>\(title)</h1><p>\(message)</p></div></body></html>
        """
        let byteCount = body.utf8.count
        return "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(byteCount)\r\nConnection: close\r\n\r\n\(body)"
    }

    // MARK: - Token Exchange

    private func exchangeCodeForToken(
        code: String,
        clientID: String,
        clientSecret: String?,
        codeVerifier: String,
        redirectURI: String
    ) async throws {
        var body = [
            "client_id": clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if let secret = clientSecret?.trimmingCharacters(in: .whitespacesAndNewlines), !secret.isEmpty {
            body["client_secret"] = secret
        }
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
