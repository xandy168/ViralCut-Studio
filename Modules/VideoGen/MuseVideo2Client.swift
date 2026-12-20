import Foundation
import ViralCutCore

/// Official Meta Model API client for Muse Video 2 (`muse-video-2.0`).
/// Verified against https://dev.meta.ai/docs/muse-video (December 2026):
/// - Create:   POST https://api.meta.ai/v1/videos (JSON body, NOT multipart)
/// - Poll:     GET  https://api.meta.ai/v1/videos/{video_id}
/// - Download: GET  https://api.meta.ai/v1/videos/{video_id}/content (MP4 H.264 24fps + AAC)
/// - Retention: Finished videos kept 30 days on Meta servers.
public actor MuseVideo2Client: VideoGenerationProviding {
    public static let modelID = "muse-video-2.0"
    public static let defaultBaseURL = URL(string: "https://api.meta.ai/v1")!

    private let baseURL: URL
    private let keychain: KeychainStore
    private let session: URLSession

    public init(
        baseURL: URL = defaultBaseURL,
        keychain: KeychainStore = .shared,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.keychain = keychain
        self.session = session
    }

    public static func buildPayload(from request: VideoGenerationRequest) -> [String: Any] {
        var payload: [String: Any] = [
            "model": modelID,
            "prompt": request.prompt,
            "duration": max(4, min(30, request.durationSeconds)),
            "ratio": request.ratio.rawValue,
            "resolution": "720p"
        ]

        if !request.referenceImageDataURLs.isEmpty {
            payload["reference_images"] = request.referenceImageDataURLs.prefix(20).map { ["image_url": $0] }
        }
        if let prevID = request.previousVideoID, !prevID.isEmpty {
            payload["previous_video"] = ["video_id": prevID]
        }
        if !request.referenceVideoIDs.isEmpty {
            payload["reference_videos"] = request.referenceVideoIDs.prefix(5).map { ["video_id": $0] }
        }
        if let safetyID = request.safetyIdentifier, !safetyID.isEmpty {
            payload["safety_identifier"] = String(safetyID.prefix(64))
        }
        return payload
    }

    public func createJob(_ request: VideoGenerationRequest) async throws -> VideoGenerationJob {
        let key = try await requireAPIKey()
        let payload = Self.buildPayload(from: request)

        var req = URLRequest(url: baseURL.appendingPathComponent("videos"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: req)
        try ensureOK(response as? HTTPURLResponse, data: data)
        return try decodeJob(from: data)
    }

    public func pollJob(id: String) async throws -> VideoGenerationJob {
        let key = try await requireAPIKey()
        var req = URLRequest(url: baseURL.appendingPathComponent("videos/\(id)"))
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        try ensureOK(response as? HTTPURLResponse, data: data)
        return try decodeJob(from: data)
    }

    /// Polls a Muse Video 2 job until `completed` or `failed`, respecting cancellation and 429 backoff.
    public func waitForCompletion(
        id: String,
        pollIntervalSeconds: Double = 12.0,
        maxAttempts: Int = 30,
        onUpdate: @Sendable (VideoGenerationJob) async -> Void = { _ in }
    ) async throws -> VideoGenerationJob {
        var backoff = max(3.0, pollIntervalSeconds)
        for _ in 0..<maxAttempts {
            try Task.checkCancellation()
            do {
                let job = try await pollJob(id: id)
                await onUpdate(job)
                switch job.status {
                case .completed, .failed:
                    return job
                case .queued, .inProgress:
                    backoff = max(3.0, pollIntervalSeconds)
                }
            } catch ViralCutError.httpError(let code, _) where code == 429 || code == 503 {
                backoff = min(backoff * 1.6, 45.0)
            }
            try await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
        }
        throw ViralCutError.invalidInput("輪詢逾時：任務 \(id) 仍在渲染中，您稍後可點擊「更新狀態」查詢結果（任務不會被取消）。")
    }

    public func downloadVideo(id: String, to destinationURL: URL) async throws -> URL {
        let key = try await requireAPIKey()
        var req = URLRequest(url: baseURL.appendingPathComponent("videos/\(id)/content"))
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        try ensureOK(response as? HTTPURLResponse, data: data)
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    public static func encodeImageFileAsDataURL(_ imageURL: URL) throws -> String {
        let data = try Data(contentsOf: imageURL)
        let ext = imageURL.pathExtension.lowercased()
        let mime = ext == "png" ? "image/png" : "image/jpeg"
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    private func requireAPIKey() async throws -> String {
        guard let key = try await keychain.load(for: .metaModelAPIKey), !key.isEmpty else {
            throw ViralCutError.missingCredential("Meta Model API Key (Muse Video 2)")
        }
        return key
    }

    private struct RawJobResponse: Decodable {
        struct RawError: Decodable {
            let code: String?
            let message: String?
            let retryable: Bool?
        }
        let id: String
        let model: String?
        let status: String
        let progress: Int?
        let size: String?
        let seconds: String?
        let error: RawError?
    }

    private func decodeJob(from data: Data) throws -> VideoGenerationJob {
        let raw = try JSONDecoder().decode(RawJobResponse.self, from: data)
        let status = VideoGenerationStatus(rawValue: raw.status) ?? .queued
        return VideoGenerationJob(
            id: raw.id,
            model: raw.model ?? Self.modelID,
            status: status,
            progress: raw.progress ?? 0,
            size: raw.size,
            seconds: raw.seconds,
            errorCode: raw.error?.code,
            errorMessage: raw.error?.message,
            retryable: raw.error?.retryable
        )
    }

    private func ensureOK(_ response: HTTPURLResponse?, data: Data) throws {
        guard let code = response?.statusCode, (200...299).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? "Meta Model API 請求失敗"
            throw ViralCutError.httpError(statusCode: response?.statusCode ?? 0, message: msg)
        }
    }
}
