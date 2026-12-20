import Foundation

/// Transparent, deterministic virality scoring model for ranking YouTube research candidates.
/// Weights: Velocity (40%), Like Rate (25%), Comment Rate (15%), Freshness (20%).
public enum ViralityScorer: Sendable {
    public struct Weights: Sendable, Hashable {
        public let velocity: Double
        public let likeRate: Double
        public let commentRate: Double
        public let freshness: Double

        public init(
            velocity: Double = 0.40,
            likeRate: Double = 0.25,
            commentRate: Double = 0.15,
            freshness: Double = 0.20
        ) {
            self.velocity = velocity
            self.likeRate = likeRate
            self.commentRate = commentRate
            self.freshness = freshness
        }

        public static let `default` = Weights()
    }

    public static func score(
        _ input: ViralityMetricsInput,
        now: Date = Date(),
        weights: Weights = .default
    ) -> ViralityBreakdown {
        let elapsedSeconds = max(now.timeIntervalSince(input.publishedAt), 60.0)
        let ageHours = elapsedSeconds / 3600.0
        let safeViews = max(input.viewCount, 0)
        let safeLikes = max(input.likeCount, 0)
        let safeComments = max(input.commentCount, 0)

        let viewsPerHour = Double(safeViews) / ageHours

        // Log-scaled velocity score (100 VPH ≈ 40, 1,000 VPH ≈ 60, 10,000 VPH ≈ 80, 100,000+ VPH = 100)
        var velocityScore = clamp((log10(max(viewsPerHour, 1.0)) / 5.0) * 100.0)
        if let baseline = input.baselineViewsPerHour, baseline > 0 {
            let ratio = viewsPerHour / baseline
            let boost = clamp((ratio - 1.0) * 10.0, min: -10.0, max: 20.0)
            velocityScore = clamp(velocityScore + boost)
        }

        // Engagement rates
        let likeRate = safeViews > 0 ? Double(safeLikes) / Double(safeViews) : 0.0
        let commentRate = safeViews > 0 ? Double(safeComments) / Double(safeViews) : 0.0

        // Target benchmarks: 8% like rate = 100 pts, 1.5% comment rate = 100 pts
        let likeScore = clamp((likeRate / 0.08) * 100.0)
        let commentScore = clamp((commentRate / 0.015) * 100.0)

        // Exponential freshness decay: half-life ~36 hours
        let freshnessScore = clamp(exp(-ageHours / 52.0) * 100.0)

        let total = clamp(
            velocityScore * weights.velocity +
            likeScore * weights.likeRate +
            commentScore * weights.commentRate +
            freshnessScore * weights.freshness
        )

        return ViralityBreakdown(
            totalScore: roundToOneDecimal(total),
            viewsPerHour: roundToOneDecimal(viewsPerHour),
            velocityScore: roundToOneDecimal(velocityScore),
            likeRate: likeRate,
            likeScore: roundToOneDecimal(likeScore),
            commentRate: commentRate,
            commentScore: roundToOneDecimal(commentScore),
            freshnessScore: roundToOneDecimal(freshnessScore)
        )
    }

    public static func rank(_ candidates: [ViralVideoCandidate]) -> [ViralVideoCandidate] {
        candidates.sorted { lhs, rhs in
            if lhs.breakdown.totalScore != rhs.breakdown.totalScore {
                return lhs.breakdown.totalScore > rhs.breakdown.totalScore
            }
            return lhs.breakdown.viewsPerHour > rhs.breakdown.viewsPerHour
        }
    }

    private static func clamp(_ value: Double, min lower: Double = 0.0, max upper: Double = 100.0) -> Double {
        Swift.max(lower, Swift.min(upper, value))
    }

    private static func roundToOneDecimal(_ value: Double) -> Double {
        (value * 10.0).rounded() / 10.0
    }
}
