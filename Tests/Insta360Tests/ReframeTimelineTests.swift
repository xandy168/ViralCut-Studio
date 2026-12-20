import XCTest
@testable import ViralCutInsta360

final class ReframeTimelineTests: XCTestCase {
    func testShortestArcYawInterpolationWrapsAcross180() {
        let keyframes = [
            ReframeKeyframe(timeSeconds: 0, yaw: 170, pitch: 0, roll: 0, fov: 90),
            ReframeKeyframe(timeSeconds: 10, yaw: -170, pitch: 10, roll: 0, fov: 70)
        ]

        let mid = ReframeTimeline.sample(keyframes: keyframes, at: 5, interpolation: .linear)
        XCTAssertEqual(mid.yaw, 180, accuracy: 0.01)
        XCTAssertEqual(mid.pitch, 5, accuracy: 0.01)
        XCTAssertEqual(mid.fov, 80, accuracy: 0.01)
    }

    func testSmoothstepClampsOutsideRange() {
        let keyframes = [
            ReframeKeyframe(timeSeconds: 2, yaw: 10, pitch: 0, roll: 0, fov: 90),
            ReframeKeyframe(timeSeconds: 8, yaw: 50, pitch: 0, roll: 0, fov: 60)
        ]
        XCTAssertEqual(ReframeTimeline.sample(keyframes: keyframes, at: 0).yaw, 10)
        XCTAssertEqual(ReframeTimeline.sample(keyframes: keyframes, at: 20).fov, 60)
    }
}
