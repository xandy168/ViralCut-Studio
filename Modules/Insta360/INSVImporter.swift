import Foundation
import AVFoundation
import ViralCutCore

public enum SphericalInputKind: String, Codable, Sendable {
    case insvDualFisheye = "insv_dual_fisheye"
    case equirectangularMP4 = "equirectangular_mp4"
    case unknown
}

public struct Spatial360AssetInfo: Identifiable, Sendable, Hashable {
    public let id: UUID
    public let url: URL
    public let filename: String
    public let inputKind: SphericalInputKind
    public let durationSeconds: Double
    public let width: Int
    public let height: Int
    public let hasV1Metadata: Bool
    public let hasV2Metadata: Bool
    public let warning: String?

    public init(
        id: UUID = UUID(),
        url: URL,
        filename: String,
        inputKind: SphericalInputKind,
        durationSeconds: Double,
        width: Int,
        height: Int,
        hasV1Metadata: Bool,
        hasV2Metadata: Bool,
        warning: String?
    ) {
        self.id = id
        self.url = url
        self.filename = filename
        self.inputKind = inputKind
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.hasV1Metadata = hasV1Metadata
        self.hasV2Metadata = hasV2Metadata
        self.warning = warning
    }
}

/// Validates Insta360 `.insv` and equirectangular `.mp4` inputs.
public enum INSVImporter: Sendable {
    public static func inspect(url: URL) async throws -> Spatial360AssetInfo {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        let kind: SphericalInputKind
        var warning: String?

        if ext == "insv" {
            kind = .insvDualFisheye
            warning = "偵測為 Insta360 原生 .insv 雙魚眼格式：本工具可讀取容器資訊並預覽，但正式縫合 (Stitch) 與防手震建議先由 Insta360 Studio 或官方 Desktop MediaSDK 匯出為 2:1 equirectangular MP4，再注入 YouTube 360 metadata。"
        } else if ext == "mp4" || ext == "mov" {
            kind = .equirectangularMP4
        } else {
            throw ViralCutError.unsupportedFormat("請匯入 .insv 或 equirectangular .mp4 / .mov 360 影片。")
        }

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let videoTrack = try await asset.loadTracks(withMediaType: .video).first
        let size = try await videoTrack?.load(.naturalSize) ?? .zero

        let width = Int(abs(size.width).rounded())
        let height = Int(abs(size.height).rounded())
        if kind == .equirectangularMP4 && height > 0 {
            let ratio = Double(width) / Double(height)
            if abs(ratio - 2.0) > 0.15 {
                warning = "此影片長寬比約為 \(String(format: "%.2f", ratio)):1（YouTube 360 標準 equirectangular 為 2:1，例如 3840×1920 或 5760×2880）。"
            }
        }

        let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        let report = data.map { SphericalMetadataInjector.inspect(mp4Data: $0) }

        return Spatial360AssetInfo(
            url: url,
            filename: url.lastPathComponent,
            inputKind: kind,
            durationSeconds: max(0, CMTimeGetSeconds(duration)),
            width: width,
            height: height,
            hasV1Metadata: report?.hasV1UUIDBox ?? false,
            hasV2Metadata: report?.hasV2SV3DBox ?? false,
            warning: warning
        )
    }
}
