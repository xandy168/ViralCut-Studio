# App Icon / Logo 設計說明 — ViralCut Studio（爆剪工坊）

## 視覺概念

ViralCut Studio 的圖示以 **「高速剪輯流 × 瞬間爆款火花」** 為核心隱喻：
- **深色黑曜石背景**（`#0B0B14` → `#171226`）：呼應專業非線性剪輯軟體（NLE）的沉浸暗色工作環境，同時讓前景漸層在高解析與小尺寸 Dock 圖示上都具備極高辨識度。
- **圓角玻璃質感播放鍵（Play Triangle）**：代表短影音播放、發布與 YouTube 平台的核心終點。
- **貫穿式多軌剪輯軌道（Timeline Tracks）**：將水平剪輯軌道無縫融入播放三角之中，象徵 AI 自動分析、9:16 切割、字幕與 360° 視角軌道。
- **對角金色切割火花（Spark Cut Line）**：在中央紫橘交匯軌道上劃出精準閃光，表現 AI 一鍵剪出「爆款精華」的瞬間張力。

## 色彩系統

| 角色 | Hex | 用途 |
|---|---|---|
| Obsidian Base | `#0B0B14` | 圖示底色、App 主背景 |
| Surface Plum | `#171226` | 漸層底緣、工作區卡片 |
| Electric Violet | `#8B5CF6` | 播放鍵左下、AI 智能與 AccentColor |
| Neon Magenta | `#D946EF` | 漸層中段能量過渡 |
| Vivid Orange | `#F97316` | 軌道右側、爆款熱度與警告/CTA |

## macOS HIG 規範與產出尺寸

使用 `scripts/generate_app_icon.py`（Pillow 超採樣圓角遮罩）依照 Apple macOS 圖示網格（1024×1024 畫布內置 824×824 圓角主體，附柔焦陰影與 1px 高光內框）產出完整 `AppIcon.appiconset`：

- `icon_16x16@1x.png` (16×16) / `icon_16x16@2x.png` (32×32)
- `icon_32x32@1x.png` (32×32) / `icon_32x32@2x.png` (64×64)
- `icon_128x128@1x.png` (128×128) / `icon_128x128@2x.png` (256×256)
- `icon_256x256@1x.png` (256×256) / `icon_256x256@2x.png` (512×512)
- `icon_512x512@1x.png` (512×512) / `icon_512x512@2x.png` (1024×1024)
- 另於 `docs/assets/` 保留 `icon_1024x1024_fullbleed.png` 與 `icon_1024x1024_macos.png` 供官網、新聞稿與 App Store Connect 使用。
