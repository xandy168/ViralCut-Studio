import Foundation
import AVFoundation
import Accelerate

public struct AudioEnergySample: Codable, Sendable, Hashable {
    public let timeSeconds: Double
    /// Normalized RMS energy in range 0.0...1.0 relative to peak sample window.
    public let normalizedEnergy: Double

    public init(timeSeconds: Double, normalizedEnergy: Double) {
        self.timeSeconds = timeSeconds
        self.normalizedEnergy = max(0, min(1, normalizedEnergy))
    }
}

public struct AudioPeakWindow: Sendable, Hashable {
    public let startTime: Double
    public let endTime: Double
    public let peakEnergy: Double
}

/// Computes normalized RMS audio energy buckets from a local video/audio track using AVAssetReader + vDSP.
/// Used to detect exciting moments, laughter, applause, or emphatic speech alongside transcript hooks.
public enum AudioEnergyAnalyzer: Sendable {
    public static func analyzeEnergyProfile(
        url: URL,
        bucketDuration: Double = 1.0
    ) async throws -> [AudioEnergySample] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: url)
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            return []
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 16_000
        ]
        let trackOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else { return [] }
        reader.add(trackOutput)
        guard reader.startReading() else { return [] }

        let samplesPerBucket = max(1, Int(16_000.0 * max(0.25, bucketDuration)))
        var rawRMS: [Double] = []
        var accumulatorSumSq: Double = 0
        var accumulatorCount: Int = 0

        while let sampleBuffer = trackOutput.copyNextSampleBuffer() {
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let byteCount = CMBlockBufferGetDataLength(blockBuffer)
            let floatCount = byteCount / MemoryLayout<Float>.size
            guard floatCount > 0 else { continue }

            var samples = [Float](repeating: 0, count: floatCount)
            let copyStatus = samples.withUnsafeMutableBytes { rawBuf in
                guard let baseAddress = rawBuf.baseAddress else { return OSStatus(-1) }
                return CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: byteCount, destination: baseAddress)
            }
            guard copyStatus == kCMBlockBufferNoErr else { continue }

            var offset = 0
            while offset < floatCount {
                let take = min(samplesPerBucket - accumulatorCount, floatCount - offset)
                samples.withUnsafeBufferPointer { buf in
                    guard let ptr = buf.baseAddress?.advanced(by: offset) else { return }
                    var sumSq: Float = 0
                    vDSP_svesq(ptr, 1, &sumSq, vDSP_Length(take))
                    accumulatorSumSq += Double(sumSq)
                }
                accumulatorCount += take
                offset += take

                if accumulatorCount >= samplesPerBucket {
                    rawRMS.append(sqrt(accumulatorSumSq / Double(accumulatorCount)))
                    accumulatorSumSq = 0
                    accumulatorCount = 0
                }
            }
        }

        if accumulatorCount > 0 {
            rawRMS.append(sqrt(accumulatorSumSq / Double(accumulatorCount)))
        }

        return normalize(rawRMS: rawRMS, bucketDuration: max(0.25, bucketDuration))
    }

    public static func normalize(rawRMS: [Double], bucketDuration: Double = 1.0) -> [AudioEnergySample] {
        guard let maxVal = rawRMS.max(), maxVal > 0 else {
            return rawRMS.enumerated().map {
                AudioEnergySample(timeSeconds: Double($0.offset) * bucketDuration, normalizedEnergy: 0)
            }
        }
        return rawRMS.enumerated().map { idx, val in
            AudioEnergySample(
                timeSeconds: Double(idx) * bucketDuration,
                normalizedEnergy: val / maxVal
            )
        }
    }

    public static func averageEnergy(
        in profile: [AudioEnergySample],
        startTime: Double,
        endTime: Double
    ) -> Double {
        let slice = profile.filter { $0.timeSeconds >= startTime && $0.timeSeconds <= endTime }
        guard !slice.isEmpty else { return 0 }
        return slice.map(\.normalizedEnergy).reduce(0, +) / Double(slice.count)
    }

    public static func findPeakWindows(
        in profile: [AudioEnergySample],
        threshold: Double = 0.72,
        minGapSeconds: Double = 6.0
    ) -> [AudioPeakWindow] {
        var peaks: [AudioPeakWindow] = []
        var windowStart: Double?
        var lastHighTime: Double = 0
        var maxEnergy: Double = 0

        for sample in profile {
            if sample.normalizedEnergy >= threshold {
                if windowStart == nil {
                    windowStart = sample.timeSeconds
                    maxEnergy = sample.normalizedEnergy
                } else {
                    maxEnergy = max(maxEnergy, sample.normalizedEnergy)
                }
                lastHighTime = sample.timeSeconds
            } else if let start = windowStart, (sample.timeSeconds - lastHighTime) >= minGapSeconds {
                peaks.append(AudioPeakWindow(startTime: start, endTime: lastHighTime + 1.0, peakEnergy: maxEnergy))
                windowStart = nil
                maxEnergy = 0
            }
        }
        if let start = windowStart {
            peaks.append(AudioPeakWindow(startTime: start, endTime: lastHighTime + 1.0, peakEnergy: maxEnergy))
        }
        return peaks.sorted { $0.peakEnergy > $1.peakEnergy }
    }
}
