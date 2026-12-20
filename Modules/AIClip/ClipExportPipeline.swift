import Foundation
import AVFoundation
import AppKit
import QuartzCore
import ViralCutCore

public enum ClipExportResolution: String, CaseIterable, Sendable, Identifiable {
    case p1080 = "1080p"
    case k4 = "4K"

    public var id: String { rawValue }

    public var targetSize: CGSize {
        switch self {
        case .p1080: return CGSize(width: 1080, height: 1920)
        case .k4: return CGSize(width: 2160, height: 3840)
        }
    }

    public var presetName: String {
        switch self {
        case .p1080: return AVAssetExportPresetHighestQuality
        case .k4: return AVAssetExportPresetHEVC3840x2160
        }
    }
}

public struct ClipExportRequest: Sendable {
    public let sourceURL: URL
    public let outputURL: URL
    public let startTime: Double
    public let endTime: Double
    public let resolution: ClipExportResolution
    public let captions: [TranscriptSegment]
    public let captionStyle: CaptionStylePreset
    public let trackingKeyframes: [TrackingKeyframe]

    public init(
        sourceURL: URL,
        outputURL: URL,
        startTime: Double,
        endTime: Double,
        resolution: ClipExportResolution = .p1080,
        captions: [TranscriptSegment] = [],
        captionStyle: CaptionStylePreset = .viralBold,
        trackingKeyframes: [TrackingKeyframe] = []
    ) {
        self.sourceURL = sourceURL
        self.outputURL = outputURL
        self.startTime = startTime
        self.endTime = endTime
        self.resolution = resolution
        self.captions = captions
        self.captionStyle = captionStyle
        self.trackingKeyframes = trackingKeyframes
    }
}

/// Exports 9:16 vertical short clips with subject-centered cropping and styled CoreAnimation subtitles.
public actor ClipExportPipeline {
    public init() {}

    public func exportVerticalClip(_ request: ClipExportRequest) async throws -> URL {
        let asset = AVURLAsset(url: request.sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideo = videoTracks.first else {
            throw ViralCutError.unsupportedFormat("來源影片無影像軌道")
        }

        let startCM = CMTime(seconds: request.startTime, preferredTimescale: 600)
        let durationCM = CMTime(seconds: max(0.5, request.endTime - request.startTime), preferredTimescale: 600)
        let timeRange = CMTimeRange(start: startCM, duration: durationCM)

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ViralCutError.unsupportedFormat("無法建立輸出視訊軌道")
        }
        try compVideo.insertTimeRange(timeRange, of: sourceVideo, at: .zero)

        if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first,
           let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)
        }

        let naturalSize = try await sourceVideo.load(.naturalSize)
        let targetSize = request.resolution.targetSize

        let scale = max(targetSize.width / max(naturalSize.width, 1), targetSize.height / max(naturalSize.height, 1))
        let scaledWidth = naturalSize.width * scale
        let avgCenterX = request.trackingKeyframes.isEmpty
            ? 0.5
            : request.trackingKeyframes.map(\.centerX).reduce(0, +) / Double(request.trackingKeyframes.count)
        let desiredLeft = scaledWidth * avgCenterX - targetSize.width / 2.0
        let clampedOffsetX = -max(0, min(max(0, scaledWidth - targetSize.width), desiredLeft))

        let transform = CGAffineTransform(scaleX: scale, y: scale)
            .translatedBy(x: clampedOffsetX / scale, y: (targetSize.height - naturalSize.height * scale) / (2.0 * scale))

        let videoComp = AVMutableVideoComposition()
        videoComp.renderSize = targetSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 30)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: durationCM)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideo)
        layerInstruction.setTransform(transform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        videoComp.instructions = [instruction]

        // Burn-in styled subtitles via CoreAnimation on the MainActor-free CALayer tree
        if !request.captions.isEmpty {
            let parentLayer = CALayer()
            let videoLayer = CALayer()
            parentLayer.frame = CGRect(origin: .zero, size: targetSize)
            videoLayer.frame = CGRect(origin: .zero, size: targetSize)
            parentLayer.addSublayer(videoLayer)

            for cue in request.captions {
                let relStart = max(0, cue.startTime - request.startTime)
                let relEnd = min(CMTimeGetSeconds(durationCM), cue.endTime - request.startTime)
                guard relEnd > relStart else { continue }

                let textLayer = CATextLayer()
                textLayer.string = cue.text
                textLayer.isWrapped = true
                textLayer.alignmentMode = .center
                textLayer.fontSize = request.resolution == .k4 ? 92 : 46
                textLayer.contentsScale = 2.0
                textLayer.frame = CGRect(
                    x: targetSize.width * 0.08,
                    y: targetSize.height * 0.16,
                    width: targetSize.width * 0.84,
                    height: request.resolution == .k4 ? 320 : 160
                )

                switch request.captionStyle {
                case .viralBold:
                    textLayer.foregroundColor = NSColor.white.cgColor
                    textLayer.backgroundColor = NSColor(red: 0.54, green: 0.36, blue: 0.96, alpha: 0.72).cgColor
                    textLayer.cornerRadius = 16
                case .kineticOrange:
                    textLayer.foregroundColor = NSColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 1.0).cgColor
                    textLayer.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
                    textLayer.cornerRadius = 14
                case .cleanMinimal:
                    textLayer.foregroundColor = NSColor.white.cgColor
                    textLayer.shadowColor = NSColor.black.cgColor
                    textLayer.shadowOpacity = 0.85
                    textLayer.shadowRadius = 6
                }

                let visibility = CAKeyframeAnimation(keyPath: "opacity")
                visibility.beginTime = AVCoreAnimationBeginTimeAtZero + relStart
                visibility.duration = relEnd - relStart
                visibility.values = [0, 1, 1, 0]
                visibility.keyTimes = [0, 0.05, 0.95, 1]
                visibility.isRemovedOnCompletion = false
                visibility.fillMode = .both
                textLayer.opacity = 0
                textLayer.add(visibility, forKey: "captionFade")
                parentLayer.addSublayer(textLayer)
            }

            videoComp.animationTool = AVVideoCompositionCoreAnimationTool(
                postProcessingAsVideoLayer: videoLayer,
                in: parentLayer
            )
        }

        if FileManager.default.fileExists(atPath: request.outputURL.path) {
            try FileManager.default.removeItem(at: request.outputURL)
        }

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: request.resolution.presetName) else {
            throw ViralCutError.unsupportedFormat("無法建立 \(request.resolution.rawValue) 匯出工作階段")
        }
        exportSession.videoComposition = videoComp
        exportSession.shouldOptimizeForNetworkUse = true

        try await exportSession.export(to: request.outputURL, as: .mp4)
        return request.outputURL
    }
}
