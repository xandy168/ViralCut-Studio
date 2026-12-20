import Foundation
import AVFoundation
import CoreGraphics
import ViralCutCore

public struct ImportedMediaAsset: Identifiable, Sendable, Hashable {
    public let id: UUID
    public let url: URL
    public let filename: String
    public let durationSeconds: Double
    public let naturalWidth: Int
    public let naturalHeight: Int
    public let frameRate: Double
    public let hasAudioTrack: Bool
    public let sourcePlatform: MediaSourcePlatform

    public init(
        id: UUID = UUID(),
        url: URL,
        filename: String,
        durationSeconds: Double,
        naturalWidth: Int,
        naturalHeight: Int,
        frameRate: Double,
        hasAudioTrack: Bool,
        sourcePlatform: MediaSourcePlatform
    ) {
        self.id = id
        self.url = url
        self.filename = filename
        self.durationSeconds = durationSeconds
        self.naturalWidth = naturalWidth
        self.naturalHeight = naturalHeight
        self.frameRate = frameRate
        self.hasAudioTrack = hasAudioTrack
        self.sourcePlatform = sourcePlatform
    }
}

public enum MediaSourcePlatform: String, Codable, Sendable, Hashable {
    case localFile
    case authorizedYouTubeLink
    case authorizedTwitchLink
    case aiGenerated
}

public struct ExternalLinkCheckResult: Sendable, Hashable {
    public let platform: MediaSourcePlatform
    public let normalizedURL: URL
    public let identifier: String
    public let notice: String
}

/// Imports local authorized media files via AVFoundation and validates external YouTube/Twitch links.
/// Note: For legal & ToS compliance, external links are NOT downloaded via scraping/circumvention.
/// Users import their own downloaded Studio/VOD master files locally.
public enum VideoImportService: Sendable {
    public static func inspectLocalVideo(url: URL) async throws -> ImportedMediaAsset {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)

        guard let firstVideo = videoTracks.first else {
            throw ViralCutError.unsupportedFormat("此檔案不包含影像軌道：\(url.lastPathComponent)")
        }

        let naturalSize = try await firstVideo.load(.naturalSize)
        let preferredTransform = try await firstVideo.load(.preferredTransform)
        let transformed = naturalSize.applying(preferredTransform)
        let fps = try await firstVideo.load(.nominalFrameRate)

        return ImportedMediaAsset(
            url: url,
            filename: url.lastPathComponent,
            durationSeconds: max(0, CMTimeGetSeconds(duration)),
            naturalWidth: Int(abs(transformed.width).rounded()),
            naturalHeight: Int(abs(transformed.height).rounded()),
            frameRate: Double(fps),
            hasAudioTrack: !audioTracks.isEmpty,
            sourcePlatform: .localFile
        )
    }

    public static func validateExternalLink(_ rawString: String) throws -> ExternalLinkCheckResult {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            throw ViralCutError.invalidInput("請輸入有效的 YouTube 或 Twitch 連結。")
        }

        if host.contains("youtube.com") || host.contains("youtu.be") {
            let id = extractYouTubeID(from: url) ?? "unknown"
            guard id != "unknown" else {
                throw ViralCutError.invalidInput("無法識別 YouTube 影片 ID，請確認連結格式。")
            }
            return ExternalLinkCheckResult(
                platform: .authorizedYouTubeLink,
                normalizedURL: URL(string: "https://www.youtube.com/watch?v=\(id)")!,
                identifier: id,
                notice: "符合 YouTube 服務條款：請從 YouTube Studio 下載您自己的原始檔後以「本機匯入」進行 AI 剪輯；連結僅供分析與中繼資料標記。"
            )
        }

        if host.contains("twitch.tv") {
            let parts = url.pathComponents.filter { $0 != "/" }
            let identifier = parts.last ?? "unknown"
            guard identifier != "unknown" else {
                throw ViralCutError.invalidInput("無法識別 Twitch VOD／剪輯 ID。")
            }
            return ExternalLinkCheckResult(
                platform: .authorizedTwitchLink,
                normalizedURL: url,
                identifier: identifier,
                notice: "符合 Twitch 服務條款：請從 Creator Dashboard 下載您自己的 VOD 後以「本機匯入」進行剪輯。"
            )
        }

        throw ViralCutError.unsupportedFormat("目前僅支援驗證 YouTube / Twitch 連結，或直接匯入本機影片檔。")
    }

    private static func extractYouTubeID(from url: URL) -> String? {
        if url.host?.lowercased().contains("youtu.be") == true {
            let id = url.pathComponents.dropFirst().first
            return id?.isEmpty == false ? id : nil
        }
        if let queryItem = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value,
           !queryItem.isEmpty {
            return queryItem
        }
        let comps = url.pathComponents
        if let shortsIdx = comps.firstIndex(of: "shorts"), shortsIdx + 1 < comps.count {
            return comps[shortsIdx + 1]
        }
        return nil
    }
}
