import Foundation
import ViralCutCore

public struct ReframeKeyframe: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var timeSeconds: Double
    /// Yaw angle in degrees (-180...180).
    public var yaw: Double
    /// Pitch angle in degrees (-90...90).
    public var pitch: Double
    /// Roll angle in degrees (-180...180).
    public var roll: Double
    /// Vertical field of view in degrees (40...120).
    public var fov: Double

    public init(
        id: UUID = UUID(),
        timeSeconds: Double,
        yaw: Double = 0,
        pitch: Double = 0,
        roll: Double = 0,
        fov: Double = 90
    ) {
        self.id = id
        self.timeSeconds = max(0, timeSeconds)
        self.yaw = yaw
        self.pitch = max(-90, min(90, pitch))
        self.roll = roll
        self.fov = max(40, min(120, fov))
    }
}

public enum ReframeInterpolation: String, Codable, Sendable, CaseIterable {
    case linear
    case smoothstep
}

public struct ReframeCameraPose: Sendable, Hashable {
    public let yaw: Double
    public let pitch: Double
    public let roll: Double
    public let fov: Double
}

/// Evaluates smoothly interpolated 360 camera poses along a user-authored keyframe timeline.
public enum ReframeTimeline: Sendable {
    public static func sample(
        keyframes: [ReframeKeyframe],
        at time: Double,
        interpolation: ReframeInterpolation = .smoothstep
    ) -> ReframeCameraPose {
        let sorted = keyframes.sorted { $0.timeSeconds < $1.timeSeconds }
        guard let first = sorted.first else {
            return ReframeCameraPose(yaw: 0, pitch: 0, roll: 0, fov: 90)
        }
        if time <= first.timeSeconds {
            return ReframeCameraPose(yaw: first.yaw, pitch: first.pitch, roll: first.roll, fov: first.fov)
        }
        guard let last = sorted.last, time < last.timeSeconds else {
            let end = sorted.last!
            return ReframeCameraPose(yaw: end.yaw, pitch: end.pitch, roll: end.roll, fov: end.fov)
        }

        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if time >= a.timeSeconds && time <= b.timeSeconds {
                let span = max(0.0001, b.timeSeconds - a.timeSeconds)
                let rawT = (time - a.timeSeconds) / span
                let t = interpolation == .smoothstep ? (rawT * rawT * (3.0 - 2.0 * rawT)) : rawT
                return ReframeCameraPose(
                    yaw: lerpAngle(a.yaw, b.yaw, t: t),
                    pitch: lerp(a.pitch, b.pitch, t: t),
                    roll: lerpAngle(a.roll, b.roll, t: t),
                    fov: lerp(a.fov, b.fov, t: t)
                )
            }
        }
        return ReframeCameraPose(yaw: first.yaw, pitch: first.pitch, roll: first.roll, fov: first.fov)
    }

    private static func lerp(_ a: Double, _ b: Double, t: Double) -> Double {
        a + (b - a) * t
    }

    /// Shortest-arc angular interpolation so yaw wraps seamlessly across ±180°.
    private static func lerpAngle(_ a: Double, _ b: Double, t: Double) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta < -180.0 { delta += 360.0 }
        return a + delta * t
    }
}
