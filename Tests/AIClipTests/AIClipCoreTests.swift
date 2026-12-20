import XCTest
import CoreGraphics
@testable import ViralCutAIClip

final class AIClipCoreTests: XCTestCase {
    func testAudioEnergyNormalizationAndPeakDetection() {
        let raw = [0.1, 0.2, 0.9, 1.0, 0.85, 0.1, 0.05, 0.05, 0.05, 0.05, 0.05, 0.05, 0.8, 0.95]
        let profile = AudioEnergyAnalyzer.normalize(rawRMS: raw, bucketDuration: 1.0)
        XCTAssertEqual(profile.count, raw.count)
        XCTAssertEqual(profile[3].normalizedEnergy, 1.0, accuracy: 0.001)

        let peaks = AudioEnergyAnalyzer.findPeakWindows(in: profile, threshold: 0.75, minGapSeconds: 4.0)
        XCTAssertEqual(peaks.count, 2)
        XCTAssertEqual(peaks[0].peakEnergy, 1.0, accuracy: 0.001)
    }

    func testHighlightAnalyzerFusesHooksQuestionsAndAudioEnergy() {
        let segs = [
            TranscriptSegment(startTime: 0, endTime: 10, text: "今天要揭開一個關鍵秘密，你一定想知道為什麼？"),
            TranscriptSegment(startTime: 10, endTime: 26, text: "實測三個最強 AI 攻略技巧，結果令人震撼！"),
            TranscriptSegment(startTime: 40, endTime: 55, text: "這一段是平淡的結尾資訊。")
        ]
        let energy = (0..<60).map { s in
            AudioEnergySample(timeSeconds: Double(s), normalizedEnergy: s < 28 ? 0.85 : 0.2)
        }
        let clips = HighlightAnalyzer.detectHighlights(
            from: segs,
            totalDuration: 60,
            energyProfile: energy,
            targetClipCount: 2
        )
        XCTAssertFalse(clips.isEmpty)
        XCTAssertGreaterThan(clips[0].viralScore, 80.0)
        XCTAssertGreaterThan(clips[0].audioEnergyScore, 70.0)
        XCTAssertTrue(clips[0].hashtags.contains("#AI工具"))
    }

    func testCaptionExporterProducesValidSRTAndVTT() {
        let segs = [
            TranscriptSegment(startTime: 5.0, endTime: 8.5, text: "哈囉大家好"),
            TranscriptSegment(startTime: 9.0, endTime: 12.25, text: "歡迎來到爆剪工坊")
        ]
        let srt = CaptionExporter.exportSRT(segments: segs, offsetSeconds: 5.0)
        XCTAssertTrue(srt.contains("00:00:00,000 --> 00:00:03,500"))
        XCTAssertTrue(srt.contains("哈囉大家好"))

        let vtt = CaptionExporter.exportVTT(segments: segs, offsetSeconds: 5.0)
        XCTAssertTrue(vtt.hasPrefix("WEBVTT"))
        XCTAssertTrue(vtt.contains("00:00:04.000 --> 00:00:07.250"))
    }

    func testClipTransformCalculatorHandles90DegreeRotationAndPan() {
        // Simulates a 1920x1080 landscape clip rotated 90° clockwise into portrait
        let rotated = CGAffineTransform(rotationAngle: .pi / 2)
        let target = CGSize(width: 1080, height: 1920)
        let tf = ClipTransformCalculator.aspectFillTransform(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: rotated,
            targetSize: target,
            normalizedCenterX: 0.5
        )
        let mapped = CGRect(origin: .zero, size: CGSize(width: 1920, height: 1080)).applying(tf)
        XCTAssertEqual(mapped.width, 1080, accuracy: 1.5)
        XCTAssertEqual(mapped.height, 1920, accuracy: 1.5)
    }

    func testVideoImportServiceValidatesYouTubeAndTwitchLinks() throws {
        let yt = try VideoImportService.validateExternalLink("https://youtu.be/dQw4w9WgXcQ")
        XCTAssertEqual(yt.platform, .authorizedYouTubeLink)
        XCTAssertEqual(yt.identifier, "dQw4w9WgXcQ")

        let shorts = try VideoImportService.validateExternalLink("https://www.youtube.com/shorts/abc123XYZ")
        XCTAssertEqual(shorts.identifier, "abc123XYZ")

        let twitch = try VideoImportService.validateExternalLink("https://www.twitch.tv/videos/987654321")
        XCTAssertEqual(twitch.platform, .authorizedTwitchLink)
        XCTAssertEqual(twitch.identifier, "987654321")
    }
}
