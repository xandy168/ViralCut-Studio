import XCTest
@testable import ViralCutCore

final class ViralityScorerTests: XCTestCase {
    func testHighVelocityFreshVideoOutranksStaleLowVelocityVideo() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let viral = ViralityScorer.score(
            ViralityMetricsInput(
                viewCount: 250_000,
                likeCount: 22_000,
                commentCount: 3_800,
                publishedAt: now.addingTimeInterval(-3600 * 2) // 2h ago
            ),
            now: now
        )

        let stale = ViralityScorer.score(
            ViralityMetricsInput(
                viewCount: 25_000,
                likeCount: 400,
                commentCount: 25,
                publishedAt: now.addingTimeInterval(-3600 * 120) // 5d ago
            ),
            now: now
        )

        XCTAssertGreaterThan(viral.totalScore, stale.totalScore)
        XCTAssertGreaterThan(viral.totalScore, 80.0)
        XCTAssertLessThan(stale.freshnessScore, 20.0)
        XCTAssertGreaterThan(viral.viewsPerHour, 100_000)
    }

    func testZeroViewsDoesNotProduceNaN() {
        let now = Date()
        let result = ViralityScorer.score(
            ViralityMetricsInput(viewCount: 0, likeCount: 0, commentCount: 0, publishedAt: now),
            now: now
        )
        XCTAssertFalse(result.totalScore.isNaN)
        XCTAssertEqual(result.likeRate, 0)
        XCTAssertEqual(result.commentRate, 0)
        XCTAssertLessThanOrEqual(result.totalScore, 100.0)
        XCTAssertGreaterThanOrEqual(result.totalScore, 0.0)
    }

    func testRankingOrdersDescendingByScore() {
        let now = Date()
        let low = ViralVideoCandidate(
            id: "low", title: "Low", channelTitle: "C", thumbnailURL: nil,
            publishedAt: now.addingTimeInterval(-72000), viewCount: 500, likeCount: 5, commentCount: 0,
            durationSeconds: 60, regionCode: "TW",
            breakdown: ViralityScorer.score(ViralityMetricsInput(viewCount: 500, likeCount: 5, commentCount: 0, publishedAt: now.addingTimeInterval(-72000)), now: now)
        )
        let high = ViralVideoCandidate(
            id: "high", title: "High", channelTitle: "C", thumbnailURL: nil,
            publishedAt: now.addingTimeInterval(-3600), viewCount: 150_000, likeCount: 12_000, commentCount: 2_000,
            durationSeconds: 45, regionCode: "TW",
            breakdown: ViralityScorer.score(ViralityMetricsInput(viewCount: 150_000, likeCount: 12_000, commentCount: 2_000, publishedAt: now.addingTimeInterval(-3600)), now: now)
        )
        let ranked = ViralityScorer.rank([low, high])
        XCTAssertEqual(ranked.map(\.id), ["high", "low"])
    }
}
