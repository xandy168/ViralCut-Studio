import Foundation

public struct HighlightClipSuggestion: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var title: String
    public var hashtags: [String]
    public var startTime: Double
    public var endTime: Double
    public var viralScore: Double
    public var hookReason: String
    public var transcriptPreview: String
    public var captionStyle: CaptionStylePreset

    public var duration: Double { max(0, endTime - startTime) }

    public init(
        id: UUID = UUID(),
        title: String,
        hashtags: [String],
        startTime: Double,
        endTime: Double,
        viralScore: Double,
        hookReason: String,
        transcriptPreview: String,
        captionStyle: CaptionStylePreset = .viralBold
    ) {
        self.id = id
        self.title = title
        self.hashtags = hashtags
        self.startTime = startTime
        self.endTime = endTime
        self.viralScore = viralScore
        self.hookReason = hookReason
        self.transcriptPreview = transcriptPreview
        self.captionStyle = captionStyle
    }
}

public enum CaptionStylePreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case viralBold = "viral_bold"
    case kineticOrange = "kinetic_orange"
    case cleanMinimal = "clean_minimal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .viralBold: return "爆款粗體紫光"
        case .kineticOrange: return "動感橘黑撞色"
        case .cleanMinimal: return "極簡電影字幕"
        }
    }
}

/// Scores transcript windows using hook keywords, question energy, pacing, and ideal Shorts length (15-58s).
public enum HighlightAnalyzer: Sendable {
    private static let hookKeywords = [
        "秘密", "關鍵", "一定要", "千萬", "崩潰", "實測", "最強", "攻略", "技巧", "結果", "突然",
        "secret", "hack", "never", "stop", "truth", "actually", "best", "crazy", "mistake", "why"
    ]

    public static func detectHighlights(
        from segments: [TranscriptSegment],
        totalDuration: Double,
        targetClipCount: Int = 5,
        preferredDuration: Double = 35.0
    ) -> [HighlightClipSuggestion] {
        guard !segments.isEmpty else {
            return fallbackWindowSlices(totalDuration: totalDuration, count: min(targetClipCount, 3))
        }

        var scoredWindows: [HighlightClipSuggestion] = []
        var idx = 0
        while idx < segments.count {
            let start = segments[idx].startTime
            let targetEnd = min(totalDuration, start + preferredDuration)

            var windowSegments: [TranscriptSegment] = []
            var cursor = idx
            while cursor < segments.count && segments[cursor].startTime < targetEnd {
                windowSegments.append(segments[cursor])
                cursor += 1
            }

            guard let lastSeg = windowSegments.last else { break }
            let end = min(totalDuration, max(lastSeg.endTime, start + 15.0))
            let combinedText = windowSegments.map(\.text).joined(separator: " ")
            let lower = combinedText.lowercased()

            var score = 52.0
            var reasons: [String] = []

            let hookHits = hookKeywords.filter { lower.contains($0) }.count
            if hookHits > 0 {
                score += Double(min(hookHits, 4)) * 7.5
                reasons.append("開頭包含 \(hookHits) 個高停留鉤子詞")
            }

            if combinedText.contains("?") || combinedText.contains("？") {
                score += 9.0
                reasons.append("含提問引發留言互動")
            }

            let wordDensity = Double(combinedText.count) / max(end - start, 1.0)
            if wordDensity >= 3.2 {
                score += 11.0
                reasons.append("資訊密度高、節奏緊湊")
            } else if wordDensity >= 2.0 {
                score += 6.0
                reasons.append("敘事節奏穩定")
            }

            let clipDuration = end - start
            if (20.0...58.0).contains(clipDuration) {
                score += 8.0
                reasons.append("長度落在 Shorts 最佳區間")
            }

            let titleSnippet = String(windowSegments[0].text.prefix(28))
            scoredWindows.append(
                HighlightClipSuggestion(
                    title: titleSnippet.isEmpty ? "精華片段 #\(scoredWindows.count + 1)" : titleSnippet,
                    hashtags: ["#Shorts", "#爆剪工坊", "#精華剪輯", "#ViralCut"],
                    startTime: start,
                    endTime: end,
                    viralScore: min(99.0, (score * 10.0).rounded() / 10.0),
                    hookReason: reasons.isEmpty ? "語音連續性佳" : reasons.joined(separator: "・"),
                    transcriptPreview: String(combinedText.prefix(140))
                )
            )

            // Advance with small overlap avoided
            idx = max(idx + 1, cursor)
        }

        return scoredWindows
            .sorted { $0.viralScore > $1.viralScore }
            .prefix(targetClipCount)
            .map { $0 }
    }

    private static func fallbackWindowSlices(totalDuration: Double, count: Int) -> [HighlightClipSuggestion] {
        guard totalDuration > 1 else { return [] }
        let sliceLen = min(40.0, totalDuration / Double(max(count, 1)))
        return (0..<count).compactMap { i in
            let start = Double(i) * sliceLen
            guard start < totalDuration else { return nil }
            let end = min(totalDuration, start + sliceLen)
            return HighlightClipSuggestion(
                title: "自動切片 #\(i + 1)",
                hashtags: ["#Shorts", "#ViralCut"],
                startTime: start,
                endTime: end,
                viralScore: 68.0 - Double(i) * 3.5,
                hookReason: "尚無逐字稿，依影片時間均分產生候選區間",
                transcriptPreview: "（建議先執行語音轉文字以提升精華偵測準確度）"
            )
        }
    }
}
