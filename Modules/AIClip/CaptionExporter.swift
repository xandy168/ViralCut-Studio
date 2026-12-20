import Foundation

public enum CaptionExportFormat: String, CaseIterable, Sendable {
    case srt
    case vtt
}

public enum CaptionExporter: Sendable {
    public static func exportSRT(segments: [TranscriptSegment], offsetSeconds: Double = 0) -> String {
        var lines: [String] = []
        for (index, seg) in segments.enumerated() {
            let start = max(0, seg.startTime - offsetSeconds)
            let end = max(start + 0.1, seg.endTime - offsetSeconds)
            lines.append("\(index + 1)")
            lines.append("\(formatTimestamp(start, separator: ",")) --> \(formatTimestamp(end, separator: ","))")
            lines.append(seg.text)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func exportVTT(segments: [TranscriptSegment], offsetSeconds: Double = 0) -> String {
        var lines: [String] = ["WEBVTT", ""]
        for seg in segments {
            let start = max(0, seg.startTime - offsetSeconds)
            let end = max(start + 0.1, seg.endTime - offsetSeconds)
            lines.append("\(formatTimestamp(start, separator: ".")) --> \(formatTimestamp(end, separator: "."))")
            lines.append(seg.text)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func formatTimestamp(_ seconds: Double, separator: String) -> String {
        let totalMS = max(0, Int((seconds * 1000.0).rounded()))
        let hours = totalMS / 3_600_000
        let minutes = (totalMS % 3_600_000) / 60_000
        let secs = (totalMS % 60_000) / 1000
        let millis = totalMS % 1000
        return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, secs, separator, millis)
    }
}
