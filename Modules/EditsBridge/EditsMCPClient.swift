import Foundation
import ViralCutCore

/// HTTP JSON-RPC 2.0 MCP client for Instagram Edits for Mac Automation Server.
/// Verified against Edits for Mac (launched Nov 5, 2026):
/// - Default endpoint: `http://127.0.0.1:19501/mcp`
/// - Auth: `Authorization: Bearer <EDITS_ACCESS_TOKEN>` (Keychain-backed)
/// - Known quirk: Edits exposes ~32 tools on Home screen vs ~274 inside an open project and may omit
///   `notifications/tools/list_changed`, so this client re-fetches `tools/list` after every `tools/call`.
public actor EditsMCPClient {
    private let keychain: KeychainStore
    private let session: URLSession
    private var config: EditsMCPConnectionConfig
    private var nextRequestID: Int = 1
    private var sessionID: String?
    public private(set) var availableTools: [EditsMCPTool] = []
    public private(set) var isInitialized = false

    public init(
        config: EditsMCPConnectionConfig = EditsMCPConnectionConfig(),
        keychain: KeychainStore = .shared,
        session: URLSession = .shared
    ) {
        self.config = config
        self.keychain = keychain
        self.session = session
    }

    public func updateConfig(_ newConfig: EditsMCPConnectionConfig) {
        self.config = newConfig
        self.isInitialized = false
        self.sessionID = nil
    }

    public func connectAndDiscover() async throws -> EditsConnectionSnapshot {
        let initResult = try await sendRPC(
            method: "initialize",
            params: [
                "protocolVersion": "2025-03-26",
                "capabilities": [String: Any](),
                "clientInfo": [
                    "name": "ViralCutStudio",
                    "version": "1.0.0"
                ]
            ]
        )

        isInitialized = true
        let serverInfo = (initResult["serverInfo"] as? [String: Any])?["name"] as? String ?? "Instagram Edits MCP"

        // Send initialized notification (best effort)
        _ = try? await sendNotification(method: "notifications/initialized")

        let tools = try await refreshTools()
        let modeNote = tools.count > 60 ? "專案編輯模式（完整工具集）" : "首頁模式（開啟專案後可解鎖完整剪輯工具）"
        return EditsConnectionSnapshot(
            isConnected: true,
            serverName: serverInfo,
            toolCount: tools.count,
            statusMessage: "已連線至 \(serverInfo)：偵測到 \(tools.count) 個 MCP 工具（\(modeNote)）"
        )
    }

    @discardableResult
    public func refreshTools() async throws -> [EditsMCPTool] {
        let result = try await sendRPC(method: "tools/list", params: [:])
        let rawTools = result["tools"] as? [[String: Any]] ?? []
        let parsed = rawTools.compactMap { item -> EditsMCPTool? in
            guard let name = item["name"] as? String else { return nil }
            return EditsMCPTool(name: name, description: item["description"] as? String)
        }
        availableTools = parsed
        return parsed
    }

    /// Calls an MCP tool on Edits and refreshes `availableTools` automatically to track screen changes.
    public func callTool(name: String, arguments: [String: Any]) async throws -> String {
        let result = try await sendRPC(
            method: "tools/call",
            params: [
                "name": name,
                "arguments": arguments
            ]
        )

        if config.autoRefreshToolsAfterCall {
            _ = try? await refreshTools()
        }

        if let content = result["content"] as? [[String: Any]],
           let firstText = content.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String {
            return firstText
        }
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted])
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    public static func buildJSONRPCRequest(id: Int, method: String, params: [String: Any]) throws -> Data {
        let envelope: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params
        ]
        return try JSONSerialization.data(withJSONObject: envelope)
    }

    /// Unwraps either plain JSON-RPC response or Streamable HTTP SSE (`data: {...}`).
    public static func extractJSONObject(from data: Data) throws -> [String: Any] {
        if let direct = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return direct
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ViralCutError.decodingError("MCP 回應無法解碼為 UTF-8")
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("data:") {
                let jsonString = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if let jsonData = jsonString.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                    return obj
                }
            }
        }
        throw ViralCutError.decodingError("MCP 回應格式非 JSON-RPC 或 SSE")
    }

    private func sendNotification(method: String) async throws {
        guard let url = config.endpointURL else {
            throw ViralCutError.invalidInput("無效的 Edits MCP 端點網址：\(config.endpointURLString)")
        }
        let token = try await keychain.load(for: .editsMCPToken) ?? ""
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let sessionID {
            req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0",
            "method": method
        ])
        _ = try await session.data(for: req)
    }

    private func sendRPC(method: String, params: [String: Any]) async throws -> [String: Any] {
        guard let url = config.endpointURL else {
            throw ViralCutError.invalidInput("無效的 Edits MCP 端點網址：\(config.endpointURLString)")
        }
        guard let token = try await keychain.load(for: .editsMCPToken), !token.isEmpty else {
            throw ViralCutError.missingCredential("Instagram Edits MCP Access Token（請至 Edits › Settings › Automation 複製）")
        }

        let requestID = nextRequestID
        nextRequestID += 1

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let sessionID {
            req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        req.httpBody = try Self.buildJSONRPCRequest(id: requestID, method: method, params: params)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ViralCutError.invalidInput("無法連線至 Instagram Edits Automation Server (\(config.endpointURLString))")
        }
        if let newSession = http.value(forHTTPHeaderField: "Mcp-Session-Id") {
            self.sessionID = newSession
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ViralCutError.httpError(statusCode: http.statusCode, message: body)
        }

        let envelope = try Self.extractJSONObject(from: data)
        if let rpcError = envelope["error"] as? [String: Any] {
            let msg = rpcError["message"] as? String ?? "未知 MCP 錯誤"
            throw ViralCutError.invalidInput("Edits MCP 錯誤：\(msg)")
        }
        return envelope["result"] as? [String: Any] ?? [:]
    }
}
