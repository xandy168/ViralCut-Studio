import AppIntents
import Foundation
import ViralCutCore
import ViralCutYouTube

/// Siri / Apple Intelligence App Intent enabling users to trigger
/// "找今天的爆款影片" directly from Siri, Spotlight, or Shortcuts.
public struct FindTrendingVideosIntent: AppIntent {
    public static let title: LocalizedStringResource = "找今天的爆款影片"
    public static let description = IntentDescription("使用 YouTube Data API v3 搜尋熱門與上升中影片，並依爆款評分排序（僅供選題分析參考）。")
    public static let openAppWhenRun: Bool = true

    @Parameter(title: "關鍵字", default: "AI 短影音")
    public var query: String

    @Parameter(title: "地區代碼", default: "TW")
    public var regionCode: String

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let client = YouTubeAPIClient()
        do {
            let results = try await client.searchRisingVideos(
                query: query,
                regionCode: regionCode,
                maxResults: 10
            )
            if let top = results.first {
                return .result(
                    dialog: "已找到 \(results.count) 支上升中影片。榜首「\(top.title)」爆款分數為 \(String(format: "%.1f", top.breakdown.totalScore)) 分，已同步至 ViralCut Studio 爆款雷達。"
                )
            }
            return .result(dialog: "目前沒有找到符合「\(query)」的最新爆款影片，請稍後再試。")
        } catch {
            return .result(dialog: "無法執行爆款搜尋：\(error.localizedDescription)")
        }
    }
}

public struct ViralCutShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindTrendingVideosIntent(),
            phrases: [
                "用 \(.applicationName) 找今天的爆款影片",
                "在 \(.applicationName) 搜尋爆款影片",
                "\(.applicationName) 爆款雷達"
            ],
            shortTitle: "找今天的爆款影片",
            systemImageName: "dot.radiowaves.left.and.right"
        )
    }
}
