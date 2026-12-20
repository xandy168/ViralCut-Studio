# Mac App Store 上架準備與送審檢查清單

## 1. App Sandbox / Hardened Runtime / Entitlements

設定檔位置：
- `App/ViralCutStudio.entitlements`
- `App/Info.plist`
- `App/PrivacyInfo.xcprivacy`

已開啟必要權限（最小權限原則）：
- `com.apple.security.app-sandbox` = `true`
- `com.apple.security.network.client` = `true`（YouTube / Meta / OpenAI API 與本機 Edits MCP `127.0.0.1`）
- `com.apple.security.files.user-selected.read-write` = `true`
- `com.apple.security.assets.movies.read-write` = `true`（相容 Instagram Edits for Mac 從 `~/Movies` 匯入素材）
- `com.apple.security.device.audio-input` = `true`
- `com.apple.security.files.bookmarks.app-scope` = `true`
- **未開啟**任何危險權限（`disable-library-validation`、`allow-jit`、`allow-unsigned-executable-memory` 全數關閉）。

ATS 設定：`NSAllowsLocalNetworking = true`（僅允許本機迴路 `127.0.0.1:19501` HTTP 連線，不關閉整體 ATS）。

---

## 2. App Store 商店文案（繁體中文 zh-Hant）

- **名稱**：ViralCut Studio - 爆剪工坊
- **副標題**：AI 爆款短影音與 360 工作站
- **類別**：影片（`public.app-category.video`）
- **關鍵字**（≤ 100 字元）：`短影音,AI剪輯,爆款,YouTube,Shorts,360影片,Insta360,字幕,影片生成,自動化`
- **簡介**：
  專為創作者打造的原生 macOS 15+ AI 短影音自動化工作站！結合六大核心模組：
  1. 爆款雷達：支援 Siri 語音「找今天的爆款影片」與每小時背景分析排程，以觀看成長率、按讚率與留言率計算 Virality Score（僅供選題分析參考）。
  2. AI 精華剪輯：匯入您自有或授權影片，自動語音轉文字（Apple Speech 裝置端 / OpenAI gpt-transcribe）、Vision 主體追蹤，一鍵匯出 9:16 1080p/4K 精華短片與字幕。
  3. AI 生成影片：直連 Meta Muse Video 2 官方 API，文字／圖片生成 4–30 秒含同步音訊影片並直接送入剪輯流程。
  4. Instagram Edits MCP 橋接：連線 Edits for Mac 本機自動化伺服器或輸出 ~/Movies 素材包。
  5. Insta360 360° 剪輯與上架：支援 .insv 與 equirectangular MP4、關鍵幀 Reframe 預覽，以純 Swift 注入 Google Spatial Media V1+V2 球面 Metadata。
  6. 發布中心：OAuth 2.0 + PKCE 連接 YouTube 頻道，排程發布 Shorts 與 360° 影片並追蹤觀看與按讚成效。

  ＊提醒：本 App 採 BYOK（自備 API 金鑰）並加密存於本機 Keychain，僅處理使用者自有或已授權內容。

---

## 3. App Store 商店文案（English）

- **Name**: ViralCut Studio
- **Subtitle**: AI Shorts & 360° Video Studio
- **Keywords**: `shorts,ai video,clip editor,youtube,360 video,insta360,captions,muse video,automation,reels`
- **Description**:
  ViralCut Studio is a native macOS 15+ AI short-video automation workstation built with Swift 6 and SwiftUI. Research rising YouTube trends with Siri App Intents and hourly scheduling, cut 9:16 highlights with on-device Apple Speech or OpenAI gpt-transcribe captions and Vision subject tracking, generate 4–30s clips with Meta Muse Video 2, bridge to Instagram Edits for Mac via MCP, inject YouTube 360° spherical metadata (V1 + V2 sv3d) in pure Swift, and schedule uploads through YouTube OAuth 2.0 + PKCE.

  Bring your own API keys—stored exclusively in your local macOS Keychain. Only edit and publish content you own or are licensed to use.

---

## 4. App Store 截圖規格清單（Mac App Store）

Mac App Store 支援以下 16:10 尺寸（至少 1 張，建議 5–8 張）：
- `2880 × 1800 px`（推薦 Retina 2x）
- `2560 × 1600 px`
- `1440 × 900 px`
- `1280 × 800 px`

建議實拍截圖清單（需於本機 Mac 執行 App 後截取）：
1. 爆款雷達：顯示分數排行卡片與 Siri 提示
2. AI 精華剪輯：顯示匯入影片、字幕與 9:16 精華卡片
3. AI 生成影片：Muse Video 2 生成參數與任務佇列
4. Edits MCP 橋接：連線成功與工具探索列表
5. 360 剪輯上架：SceneKit 球面預覽與 V1+V2 注入狀態
6. 發布中心：YouTube 頻道已連接與成效數據

---

## 5. 本機 Mac 送審前檢查清單（Archive & Validation）

- [ ] 在本機 Mac 執行 `brew install xcodegen && ./scripts/bootstrap_and_verify.sh`
- [ ] 在 Xcode 設定有效的 `DEVELOPMENT_TEAM` 與 Mac App Store 簽章憑證
- [ ] 確認 `ViralCutStudioTests` 全部通過（綠色勾勾）
- [ ] 確認 `Product → Archive` 成功並於 Organizer 執行 `Validate App`（零錯誤）
- [ ] 檢查 `Contents/Library/LaunchAgents/com.ymlego.viralcut.hourly.plist` 審核說明（若決定不使用背景 LaunchAgent，可於 `project.yml` 移除該 copyFiles phase）
- [ ] 確認 App Store Connect 的隱私權標籤與 `App/PrivacyInfo.xcprivacy` 一致
- [ ] 部署 `docs/site/` 至 `https://viralcut.ymlego.com`，確認 `https://viralcut.ymlego.com/privacy.html` 可公開存取
- [ ] 替換官網與 README 中的設計概念圖為 macOS 實機執行截圖
- [ ] 確認版權聲明與 YouTube API 服務條款遵循聲明清楚可見
- [ ] 填寫 App Review 測試說明（BYOK 架構，提供測試用演示或說明如何使用 Apple Speech 離線功能測試）
