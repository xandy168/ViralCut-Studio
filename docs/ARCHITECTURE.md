# 系統架構說明 — ViralCut Studio（爆剪工坊）

```mermaid
flowchart TD
    App["ViralCutStudio (macOS 15+ SwiftUI App + MenuBarExtra + AppIntents)"]
    AppState["AppState (@Observable @MainActor)"]

    Core["ViralCutCore (Models / KeychainStore / ViralityScorer / HourlyScheduler / QuotaTracker)"]
    YouTube["ViralCutYouTube (YouTubeAPIClient / YouTubeOAuthManager PKCE)"]
    AIClip["ViralCutAIClip (VideoImport / Speech & OpenAI STT / HighlightAnalyzer / Vision Tracker / Export)"]
    VideoGen["ViralCutVideoGen (MuseVideo2Client / AlternateVideoGateway)"]
    Edits["ViralCutEditsBridge (EditsMCPClient HTTP JSON-RPC / EditsPackageExporter)"]
    Insta360["ViralCutInsta360 (INSVImporter / ReframeTimeline / Pure-Swift SphericalMetadataInjector)"]
    Pub["ViralCutPublishing (PublishingCoordinator / PublishStore)"]

    App --> AppState
    AppState --> Core
    AppState --> YouTube
    AppState --> AIClip
    AppState --> VideoGen
    AppState --> Edits
    AppState --> Insta360
    AppState --> Pub

    YouTube --> Core
    AIClip --> Core
    VideoGen --> Core
    Edits --> Core
    Insta360 --> Core
    Pub --> Core
    Pub --> YouTube
    Pub --> Insta360
```

## 並行安全設計（Swift 6 Strict Concurrency）

- 跨模組資料模型全數為 `Sendable` struct/enum。
- 所有網路、Keychain、檔案持久化與影音匯出服務皆封裝為 `actor`（`KeychainStore`、`QuotaTracker`、`YouTubeAPIClient`、`TranscriptionService`、`SubjectTracker`、`ClipExportPipeline`、`MuseVideo2Client`、`EditsMCPClient`、`PublishStore`、`PublishingCoordinator`）。
- UI 狀態與 `NSBackgroundActivityScheduler` / `ASWebAuthenticationSession` 嚴格限制於 `@MainActor`。
- 啟用 `SWIFT_STRICT_CONCURRENCY: complete`，於 Xcode 16+ / Swift 6 編譯時驗證零資料競爭。
