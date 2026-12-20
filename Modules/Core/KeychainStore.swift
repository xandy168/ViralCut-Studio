import Foundation
import Security

public enum CredentialKey: String, CaseIterable, Sendable, Identifiable {
    case youtubeAPIKey = "youtube_api_key"
    case youtubeOAuthClientID = "youtube_oauth_client_id"
    case youtubeOAuthClientSecret = "youtube_oauth_client_secret"
    case youtubeOAuthAccessToken = "youtube_oauth_access_token"
    case youtubeOAuthRefreshToken = "youtube_oauth_refresh_token"
    case openAIAPIKey = "openai_api_key"
    case metaModelAPIKey = "meta_model_api_key"
    case alternateVideoAPIKey = "alternate_video_api_key"
    case editsMCPToken = "edits_mcp_access_token"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .youtubeAPIKey: return "YouTube Data API v3 Key"
        case .youtubeOAuthClientID: return "Google OAuth Client ID (Desktop app)"
        case .youtubeOAuthClientSecret: return "Google OAuth Client Secret (Desktop app)"
        case .youtubeOAuthAccessToken: return "YouTube OAuth Access Token"
        case .youtubeOAuthRefreshToken: return "YouTube OAuth Refresh Token"
        case .openAIAPIKey: return "OpenAI API Key (語音轉文字 / gpt-transcribe)"
        case .metaModelAPIKey: return "Meta Model API Key (Muse Video 2)"
        case .alternateVideoAPIKey: return "備援影片生成 API Key (fal.ai / OpenRouter)"
        case .editsMCPToken: return "Instagram Edits MCP Access Token"
        }
    }

    public var isUserEditable: Bool {
        switch self {
        case .youtubeOAuthAccessToken, .youtubeOAuthRefreshToken:
            return false
        default:
            return true
        }
    }

    public struct ApplicationLink: Identifiable, Sendable, Hashable {
        public let title: String
        public let url: URL
        public var id: String { url.absoluteString + title }

        public init(title: String, url: URL) {
            self.title = title
            self.url = url
        }
    }

    public var applicationLinks: [ApplicationLink] {
        switch self {
        case .youtubeAPIKey:
            return [
                ApplicationLink(title: "申請 API Key", url: URL(string: "https://console.cloud.google.com/apis/credentials")!),
                ApplicationLink(title: "啟用 YouTube API", url: URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com")!)
            ]
        case .youtubeOAuthClientID, .youtubeOAuthClientSecret:
            return [
                ApplicationLink(title: "管理 OAuth 用戶端", url: URL(string: "https://console.cloud.google.com/auth/clients")!)
            ]
        case .openAIAPIKey:
            return [
                ApplicationLink(title: "申請 API Key", url: URL(string: "https://platform.openai.com/api-keys")!)
            ]
        case .metaModelAPIKey:
            return [
                ApplicationLink(title: "前往 Meta AI 申請", url: URL(string: "https://dev.meta.ai/")!)
            ]
        case .alternateVideoAPIKey:
            return [
                ApplicationLink(title: "fal.ai 申請", url: URL(string: "https://fal.ai/dashboard/keys")!),
                ApplicationLink(title: "OpenRouter 申請", url: URL(string: "https://openrouter.ai/keys")!)
            ]
        case .editsMCPToken:
            return [
                ApplicationLink(title: "下載 Edits for Mac", url: URL(string: "https://edits.instagram.com/desktop/")!)
            ]
        case .youtubeOAuthAccessToken, .youtubeOAuthRefreshToken:
            return []
        }
    }

    public var setupHint: String? {
        switch self {
        case .youtubeAPIKey:
            return "在 Google Cloud 建立專案 → 啟用 YouTube Data API v3 → 建立 API 金鑰。"
        case .youtubeOAuthClientID:
            return "建立 Desktop app 類型用戶端；登入時自動使用本機 http://127.0.0.1 迴路重導向（PKCE）。"
        case .youtubeOAuthClientSecret:
            return "Google token 端點對 Desktop app 用戶端要求同時提供 Client Secret（加密存於本機 Keychain）。"
        case .openAIAPIKey:
            return "選填。預設使用免費本機 Apple Speech；僅於選擇雲端 gpt-transcribe 時需要。"
        case .metaModelAPIKey:
            return "選填。登入 Meta AI Developer 取得 Model API Key 以呼叫 muse-video-2.0。"
        case .alternateVideoAPIKey:
            return "選填。當不使用 Meta 官方直連時，可改用 fal.ai 或 OpenRouter。"
        case .editsMCPToken:
            return "選填（Apple Silicon Mac）。開啟 Edits › Settings › Automation › Enable Automation Server 後複製 Token。"
        case .youtubeOAuthAccessToken, .youtubeOAuthRefreshToken:
            return nil
        }
    }
}

public protocol SecretStoring: Sendable {
    func save(_ value: String, for key: CredentialKey) async throws
    func load(for key: CredentialKey) async throws -> String?
    func delete(for key: CredentialKey) async throws
}

/// Actor-isolated macOS Keychain wrapper storing API keys and OAuth tokens securely.
public actor KeychainStore: SecretStoring {
    public static let shared = KeychainStore()

    private let service: String

    public init(service: String = "com.ymlego.viralcut.credentials") {
        self.service = service
    }

    public func save(_ value: String, for key: CredentialKey) async throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try await delete(for: key)
            return
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw ViralCutError.invalidInput("無法編碼金鑰字串：\(key.rawValue)")
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]

        // Delete existing entry before adding updated item
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw ViralCutError.invalidInput("Keychain 寫入失敗 (OSStatus \(status))")
        }
    }

    public func load(for key: CredentialKey) async throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data else {
            throw ViralCutError.invalidInput("Keychain 讀取失敗 (OSStatus \(status))")
        }
        return String(data: data, encoding: .utf8)
    }

    public func delete(for key: CredentialKey) async throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ViralCutError.invalidInput("Keychain 刪除失敗 (OSStatus \(status))")
        }
    }

    public func maskedPreview(for key: CredentialKey) async -> String {
        guard let value = try? await load(for: key), !value.isEmpty else {
            return "未設定"
        }
        if value.count <= 8 {
            return "••••••"
        }
        return "\(value.prefix(4))••••\(value.suffix(4))"
    }
}
