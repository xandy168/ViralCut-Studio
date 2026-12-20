# 第三方 API 與平台能力查證報告（2026 年 12 月 20 日）

本專案所有外部整合皆先查證官方文件或公開技術實測結果後才進行實作，絕不編造不存在的 API。

---

## 1. Meta Muse Video 2 API

- **查證狀態**：✅ **官方已公開可用**（2026 年 12 月 15–16 日發布）
- **官方文件**：`https://dev.meta.ai/docs/muse-video`
- **技術細節**：
  - Base URL：`https://api.meta.ai/v1`
  - Model ID：`muse-video-2.0`
  - 建立任務：`POST /v1/videos`（**必須使用 JSON body**；OpenAI SDK 的 multipart 表單會被拒絕）
  - 查詢進度：`GET /v1/videos/{video_id}`（`queued` / `in_progress` / `completed` / `failed`）
  - 下載成片：`GET /v1/videos/{video_id}/content`（輸出 720p H.264 24fps MP4 + AAC 音訊）
  - 長度與比例：4–30 秒，`16:9` / `9:16` / `4:3` / `3:4` / `1:1` / `21:9`
  - 支援功能：文字生成影片、參考圖片（最多 20 張，`@Image1`）、參考影片（最多 5 支）、參考音訊（最多 5 段）、`previous_video` 續接
  - 保留期限：成品於 Meta 伺服器保留 30 天
- **備援閘道**：亦於 `AlternateVideoProvider.swift` 列出 `fal.ai`、`OpenRouter`、`Runware` 等公開提供 Muse Video 2 的替代平台。

---

## 2. Instagram Edits for Mac MCP / Automation Server

- **查證狀態**：✅ **官方 Mac 版已上線並內建本機 MCP Automation Server**（2026 年 11 月 5 日發布）
- **官方下載頁**：`https://edits.instagram.com/desktop/`（限 **Apple Silicon M1+** Mac）
- **技術細節**：
  - 啟用方式：Edits › `Settings` › `Automation` › 開啟 `Enable Automation Server`
  - 預設端點：`http://127.0.0.1:19501/mcp`（Streamable HTTP JSON-RPC MCP）
  - 驗證方式：`Authorization: Bearer <ACCESS_TOKEN>`（儲存於 macOS Keychain）
- **已知實務限制（已於 `EditsMCPClient.swift` 與 `EditsPackageExporter.swift` 處理）**：
  1. **工具清單動態變更**：首頁模式顯示約 32 個工具，開啟專案後顯示約 274 個工具；Edits 雖宣告 `tools.listChanged: true` 但有時不送通知，因此本客戶端在每次 `tools/call` 後自動重新執行 `tools/list`。
  2. **沙盒匯入路徑限制**：Edits for Mac 受沙盒保護，社群實測僅可靠匯入 `~/Movies` 內的完整絕對路徑（不展開 `~`）。
  3. **音樂庫授權限制**：透過自動化觸發的匯出可能略過 Instagram 音樂庫授權曲目；若需音樂庫曲目請改由 Edits 視窗手動匯出。
  4. **無法自動發佈**：MCP 工具涵蓋剪輯與匯出，不支援直接發佈或排程至 Instagram。
- **備援方案**：同步實作 `EditsPackageExporter`，一鍵將影片與 SRT 字幕打包至 `~/Movies/ViralCut-Edits/<project>/`（附 `manifest.json` 絕對路徑清單）並開啟 Edits。

---

## 3. YouTube Data API v3 配額與 360 上傳

- **查證狀態**：✅ **官方文件確認（2025/12/04 更新配額）**
- **官方文件**：`https://developers.google.com/youtube/data/determine_quota_cost`
- **預設每日配額**（美國太平洋時間午夜重置）：
  - `search.list`：**100 次／日**（每小時 1 次 = 24 次／日，充裕）
  - `videos.insert`：**100 次／日**（2025/12 起單次上傳計算自 ~1600 units 調整為 ~100 units）
  - 其餘端點合併：**10,000 units／日**（`videos.list?chart=mostPopular` 僅耗 1 unit！）
- **審核限制**：未通過 YouTube API Compliance Audit 的專案，上傳影片預設強制為 `private` 狀態。
- **360° 球面 Metadata**：採用 Google Spatial Media **V1 UUID (`ffcc8263-f855-4a93-8814-587a02521fdd`)** 與 **V2 (`st3d` + `sv3d`/`prhd`/`equi`)** 規範，由純 Swift `SphericalMetadataInjector` 寫入，並自動修正 faststart MP4 的 `stco`/`co64` offset。

---

## 4. 語音轉文字引擎（Speech-to-Text）

- **Apple Speech (`SFSpeechRecognizer`, macOS 15+)**：免費、支援本機裝置端辨識，預設引擎。
  - 補充：macOS 26 (Tahoe) 已推出更快的 `SpeechAnalyzer` API；本專案為相容 macOS 15 最低版本先使用 `SFSpeechRecognizer`。
- **OpenAI Audio Transcriptions API**（`POST /v1/audio/transcriptions`，25 MB 上限）：
  - **重大異動**：OpenAI 已公告將於 **2027 年 2 月 26 日停用 `whisper-1` 與 `gpt-4o-transcribe`**，建議改用 `gpt-transcribe`（約 $0.0045/分鐘）。
  - 本專案同時提供 `gpt-transcribe`（預設建議）與標記棄用警示的 `whisper-1` 選項。

---

## 5. macOS 背景排程方案評估（Mac App Store Sandbox）

| 方案 | App 關閉時可執行 | Mac App Store 相容性 | 說明與限制 |
|---|---|---|---|
| `BGTaskScheduler` (`BackgroundTasks`) | 視平台而定 | 主要針對 iOS/iPadOS | macOS 上不作為定期桌面任務主力 |
| `NSBackgroundActivityScheduler` | 否（需 App/MenuBar 開啟） | ✅ 完全相容 | **本專案預設方案**，省電且受系統排程管理 |
| `SMAppService.agent` (LaunchAgent) | ✅ 可 | ⚠️ 需合理說明審核 | 已附 `com.ymlego.viralcut.hourly.plist` 範本於 `Contents/Library/LaunchAgents/`，需使用者於「系統設定 → 登入項目」核准 |

---

## 6. Insta360 `.insv` 與 360 縫合限制

- Insta360 `.insv` 本質為雙魚眼（Dual-Fisheye）MP4 容器，完整球面縫合與防手震依賴官方閉源 **Insta360 Desktop MediaSDK** 或 Insta360 Studio。
- 本專案 `INSVImporter` 可讀取 `.insv` 與 equirectangular MP4 並檢查 Metadata，但 UI 會提醒使用者先將雙魚眼原始檔縫合為 2:1 equirectangular MP4，再透過本工具進行 Reframe 預覽、注入 V1+V2 球面 Metadata 並自動上傳 YouTube。
