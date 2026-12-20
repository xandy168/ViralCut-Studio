# ViralCut Studio · 爆剪工坊

<p align="center">
  <img src="docs/assets/icon_1024x1024_macos.png" width="140" alt="ViralCut Studio App Icon" />
</p>

<p align="center">
  <strong>AI 爆款短影音與 360° 影片自動化工作站（macOS 15+ · Swift 6 · SwiftUI）</strong><br/>
  官網：<a href="https://viralcut.ymlego.com">https://viralcut.ymlego.com</a>
</p>

---

> **開發環境說明（重要）**：本專案完整原始碼、XcodeGen 設定、Mac App Store Sandbox/Entitlements/PrivacyInfo、App Icon Set、官網與單元測試已於 **Ubuntu 24.04 Linux 環境** 建置並完成靜態／二進位參考驗證；由於該環境不含 macOS / Xcode / `xcodebuild` / 簽章憑證，**實際的 `xcodebuild` 編譯、XCTest 執行、Xcode Debug、Archive 驗證與實機截圖必須在您的本機 Mac 執行**（提供一鍵驗證腳本 [`scripts/bootstrap_and_verify.sh`](scripts/bootstrap_and_verify.sh)）。

## 介面設計概念預覽

![ViralCut Studio UI Concept Preview](docs/assets/ui_concept_preview.jpg)

*註：此圖為介面設計概念預覽（UI Concept Preview），待本機 Mac 編譯啟動後替換為實拍截圖。*

---

## 核心功能模組

1. **爆款雷達（Core + YouTube + AppIntents）**
   - Siri / Apple Intelligence 語音指令：「用 ViralCut Studio 找今天的爆款影片」
   - 每小時自動分析：採用 `NSBackgroundActivityScheduler`（主）與可選 `SMAppService` LaunchAgent 範本
   - `ViralityScorer` 評分：觀看成長率（40%）＋按讚率（25%）＋留言率（15%）＋發布新鮮度（20%）
   - 內建 `QuotaTracker`，精準守護 YouTube Data API v3 **2026 配額**（每日 100 次 `search.list`、100 次 `videos.insert`、10,000 units 一般配額）
2. **AI 精華剪輯（AIClip）**
   - 本機 MP4/MOV 匯入＋YouTube/Twitch 連結格式驗證（不抓取他人版權影片）
   - 支援 **Apple Speech 裝置端**（免費）與 **OpenAI `gpt-transcribe`**（並註記 `whisper-1` 將於 2027/02/26 停用）
   - 爆紅鉤子評分、Vision 人像/顯著性自動構圖追蹤（9:16 Auto-Reframe）、SRT/VTT 匯出與 CoreAnimation 字幕燒錄（1080p / 4K）
3. **AI 生成影片（VideoGen）**
   - 實作已查證公開可用的 **Meta Muse Video 2 API**（`POST https://api.meta.ai/v1/videos`，模型 `muse-video-2.0`，JSON HTTP 格式）
   - 支援文字生影片、參考圖片生影片、續接鏡頭、片段編輯；成片可直接送入 AI 精華剪輯
   - 同時收錄 `fal.ai` / `OpenRouter` / `Runware` 備援閘道設定
4. **Instagram Edits MCP 橋接（EditsBridge）**
   - 實作針對 **Edits for Mac（2026/11 上線）** 本機 HTTP MCP Server（`http://127.0.0.1:19501/mcp`）的 JSON-RPC 2.0 客戶端
   - 自動處理「首頁 32 工具 → 專案 274 工具」切換未發通知的已知問題（每次呼叫後重抓 `tools/list`）
   - 附 `~/Movies/ViralCut-Edits/` 絕對路徑素材包備援匯出器
5. **Insta360 360° 剪輯與上架（Insta360）**
   - `.insv` 與 2:1 equirectangular MP4 檢測＋SceneKit 球面關鍵幀預覽（最短路徑 Yaw 插值）
   - **純 Swift `SphericalMetadataInjector`**：寫入 Google Spatial Media **V1 UUID (`ffcc8263-f855-4a93-8814-587a02521fdd`)** 與 **V2 (`st3d`/`sv3d`/`prhd`/`equi`)** boxes，並自動修正 faststart MP4 的 `stco`/`co64` offset（免內嵌外部二進位，完全相容 Mac App Store 沙盒）
6. **發布中心（Publishing）**
   - `ASWebAuthenticationSession` + PKCE 連接 YouTube 頻道
   - 短片與 360° 影片一鍵／排程上傳（`publishAt`）＋觀看數／按讚數同步

---

## 系統架構圖

詳見 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)。模組依賴：`ViralCutStudio` → `Core` / `YouTube` / `AIClip` / `VideoGen` / `EditsBridge` / `Insta360` / `Publishing`。

---

## 在本機 Mac 安裝與編譯步驟

```bash
# 1. 安裝 XcodeGen
brew install xcodegen

# 2. 產生 .xcodeproj、編譯並執行全部 Unit Tests
cd ViralCut-Studio
./scripts/bootstrap_and_verify.sh

# 3. 若要同時產出 Mac App Store Archive
DEVELOPMENT_TEAM=YOUR_TEAM_ID ./scripts/bootstrap_and_verify.sh
```

亦可用 Xcode 開啟 `ViralCutStudio.xcodeproj` 直接 Debug 與 Archive。

---

## API Key 設定教學（BYOK · Keychain 加密儲存）

啟動 App 後打開 **設定（⌘,）**，填入並儲存您自己的金鑰：
- **YouTube Data API v3 Key**：Google Cloud Console 啟用 YouTube Data API v3 取得。
- **Google OAuth Client ID (macOS Desktop)**：設定重定向 URI `com.ymlego.viralcut:/oauth2redirect`。
- **OpenAI API Key**（選填）：若選用雲端 `gpt-transcribe` 時填寫；預設 Apple Speech 裝置端無需金鑰。
- **Meta Model API Key**（選填）：至 `dev.meta.ai` 取得以使用 Muse Video 2。
- **Instagram Edits MCP Access Token**（選填）：開啟 Edits for Mac › `Settings` › `Automation` › `Enable Automation Server` 後複製。

---

## 已知限制與版權聲明

- 完整查證報告與平台限制請見 [`docs/API_VERIFICATION_REPORT.md`](docs/API_VERIFICATION_REPORT.md)。
- Mac App Store 送審文件、雙語文案與截圖規格請見 [`docs/APP_STORE_SUBMISSION.md`](docs/APP_STORE_SUBMISSION.md)。
- App Icon 設計說明請見 [`docs/ICON_DESIGN.md`](docs/ICON_DESIGN.md)。
- 官網原始碼（`https://viralcut.ymlego.com`）位於 [`docs/site/`](docs/site/)。
- **版權聲明**：所有剪輯、字幕與發布功能僅處理使用者自有或已取得合法授權的內容；爆款搜尋結果僅供選題分析參考。

## 授權條款

[MIT License](LICENSE)
