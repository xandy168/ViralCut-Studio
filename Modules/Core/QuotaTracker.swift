import Foundation

/// Tracks YouTube Data API v3 daily quota using the Dec 2025 / 2026 quota buckets:
/// - 100 `search.list` calls/day
/// - 100 `videos.insert` calls/day (~100 units per upload in updated calculator)
/// - 10,000 units/day combined for other read/update endpoints
public struct QuotaSnapshot: Codable, Sendable, Hashable {
    public let dayKey: String
    public var searchCallsUsed: Int
    public var uploadCallsUsed: Int
    public var generalUnitsUsed: Int

    public static let maxDailySearchCalls = 100
    public static let maxDailyUploadCalls = 100
    public static let maxDailyGeneralUnits = 10_000

    public init(
        dayKey: String,
        searchCallsUsed: Int = 0,
        uploadCallsUsed: Int = 0,
        generalUnitsUsed: Int = 0
    ) {
        self.dayKey = dayKey
        self.searchCallsUsed = searchCallsUsed
        self.uploadCallsUsed = uploadCallsUsed
        self.generalUnitsUsed = generalUnitsUsed
    }

    public var remainingSearchCalls: Int { max(0, Self.maxDailySearchCalls - searchCallsUsed) }
    public var remainingUploadCalls: Int { max(0, Self.maxDailyUploadCalls - uploadCallsUsed) }
    public var remainingGeneralUnits: Int { max(0, Self.maxDailyGeneralUnits - generalUnitsUsed) }
}

public actor QuotaTracker {
    public static let shared = QuotaTracker()

    private let defaults: UserDefaults?
    private let storageKey = "com.ymlego.viralcut.youtube.quota"
    private var snapshot: QuotaSnapshot

    public init(defaults: UserDefaults? = .standard, now: Date = Date()) {
        self.defaults = defaults
        let today = Self.pacificDayKey(for: now)
        if let defaults,
           let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(QuotaSnapshot.self, from: data),
           decoded.dayKey == today {
            self.snapshot = decoded
        } else {
            self.snapshot = QuotaSnapshot(dayKey: today)
        }
    }

    public func currentSnapshot(now: Date = Date()) -> QuotaSnapshot {
        rolloverIfNeeded(now: now)
        return snapshot
    }

    public func consumeSearchCall(count: Int = 1, now: Date = Date()) throws {
        rolloverIfNeeded(now: now)
        guard snapshot.searchCallsUsed + count <= QuotaSnapshot.maxDailySearchCalls else {
            throw ViralCutError.quotaExceeded("今日 YouTube search.list 呼叫已達 \(QuotaSnapshot.maxDailySearchCalls) 次上限（美國太平洋時間午夜重置）。")
        }
        snapshot.searchCallsUsed += count
        persist()
    }

    public func consumeUploadCall(count: Int = 1, now: Date = Date()) throws {
        rolloverIfNeeded(now: now)
        guard snapshot.uploadCallsUsed + count <= QuotaSnapshot.maxDailyUploadCalls else {
            throw ViralCutError.quotaExceeded("今日 YouTube videos.insert 上傳已達 \(QuotaSnapshot.maxDailyUploadCalls) 次上限。")
        }
        snapshot.uploadCallsUsed += count
        snapshot.generalUnitsUsed += 100 * count
        persist()
    }

    public func consumeGeneralUnits(_ units: Int, now: Date = Date()) throws {
        rolloverIfNeeded(now: now)
        guard snapshot.generalUnitsUsed + units <= QuotaSnapshot.maxDailyGeneralUnits else {
            throw ViralCutError.quotaExceeded("今日 YouTube API 一般配額已達 \(QuotaSnapshot.maxDailyGeneralUnits) 單位上限。")
        }
        snapshot.generalUnitsUsed += units
        persist()
    }

    private func rolloverIfNeeded(now: Date) {
        let today = Self.pacificDayKey(for: now)
        if snapshot.dayKey != today {
            snapshot = QuotaSnapshot(dayKey: today)
            persist()
        }
    }

    private func persist() {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: storageKey)
    }

    /// YouTube Data API quotas reset daily at midnight Pacific Time.
    public static func pacificDayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
