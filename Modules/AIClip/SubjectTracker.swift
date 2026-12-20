import Foundation
import AVFoundation
import Vision
import CoreGraphics

public struct TrackingKeyframe: Codable, Sendable, Hashable {
    public let timeSeconds: Double
    /// Normalized horizontal center (0.0 = left edge, 0.5 = center, 1.0 = right edge).
    public let centerX: Double
    public let confidence: Float

    public init(timeSeconds: Double, centerX: Double, confidence: Float) {
        self.timeSeconds = timeSeconds
        self.centerX = max(0, min(1, centerX))
        self.confidence = confidence
    }
}

/// Detects the primary human subject or salient region using Apple Vision for 9:16 auto-reframe.
public actor SubjectTracker {
    public init() {}

    public func trackSubject(
        in videoURL: URL,
        timeRange: CMTimeRange,
        sampleInterval: Double = 0.5
    ) async throws -> [TrackingKeyframe] {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 360)

        let start = CMTimeGetSeconds(timeRange.start)
        let end = start + CMTimeGetSeconds(timeRange.duration)
        var times: [Double] = []
        var t = start
        while t < end {
            times.append(t)
            t += max(0.25, sampleInterval)
        }

        var rawKeyframes: [TrackingKeyframe] = []
        for seconds in times {
            let cmTime = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil) else {
                continue
            }
            let kf = detectPrimaryCenterX(in: cgImage, at: seconds)
            rawKeyframes.append(kf)
        }

        return Self.smoothKeyframes(rawKeyframes)
    }

    private func detectPrimaryCenterX(in cgImage: CGImage, at seconds: Double) -> TrackingKeyframe {
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let humanReq = VNDetectHumanRectanglesRequest()
        humanReq.upperBodyOnly = true

        if (try? handler.perform([humanReq])) != nil,
           let best = humanReq.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
            return TrackingKeyframe(timeSeconds: seconds, centerX: Double(best.boundingBox.midX), confidence: best.confidence)
        }

        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()
        if (try? handler.perform([saliencyReq])) != nil,
           let salient = saliencyReq.results?.first?.salientObjects?.first {
            return TrackingKeyframe(timeSeconds: seconds, centerX: Double(salient.boundingBox.midX), confidence: salient.confidence)
        }

        return TrackingKeyframe(timeSeconds: seconds, centerX: 0.5, confidence: 0.2)
    }

    /// Exponential moving average smoothing to avoid jittery horizontal panning.
    public static func smoothKeyframes(_ input: [TrackingKeyframe], alpha: Double = 0.28) -> [TrackingKeyframe] {
        guard let first = input.first else { return [] }
        var smoothed: [TrackingKeyframe] = [first]
        var prevX = first.centerX

        for kf in input.dropFirst() {
            let blended = prevX * (1.0 - alpha) + kf.centerX * alpha
            smoothed.append(TrackingKeyframe(timeSeconds: kf.timeSeconds, centerX: blended, confidence: kf.confidence))
            prevX = blended
        }
        return smoothed
    }
}
