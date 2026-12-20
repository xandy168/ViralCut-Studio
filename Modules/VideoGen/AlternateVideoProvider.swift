import Foundation

/// Catalog of verified alternate gateways offering Muse Video 2 or compatible API access (December 2026).
public enum AlternateVideoGateway: String, CaseIterable, Sendable, Identifiable {
    case metaDirect = "meta_direct"
    case falAI = "fal_ai"
    case openRouter = "openrouter"
    case runware = "runware"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .metaDirect: return "Meta Model API（官方直連 / muse-video-2.0）"
        case .falAI: return "fal.ai（meta/muse-video-2/text-to-video）"
        case .openRouter: return "OpenRouter（meta/muse-video-2）"
        case .runware: return "Runware（Meta Muse Video 2 API）"
        }
    }

    public var documentationURL: URL {
        switch self {
        case .metaDirect: return URL(string: "https://dev.meta.ai/docs/muse-video")!
        case .falAI: return URL(string: "https://fal.ai/models/meta/muse-video-2/text-to-video")!
        case .openRouter: return URL(string: "https://openrouter.ai/meta/muse-video-2")!
        case .runware: return URL(string: "https://runware.ai/docs/models/meta-muse-video-2")!
        }
    }

    public var pricingSummary: String {
        switch self {
        case .metaDirect: return "官方 JSON API，輸出 720p H.264 24fps + AAC，保留 30 天。"
        case .falAI: return "託管佇列端點，支援 4-30 秒文字生影片。"
        case .openRouter: return "約 $0.08/秒起（依平台即時費率為準）。"
        case .runware: return "支援角色一致性與同步音效對白。"
        }
    }
}
