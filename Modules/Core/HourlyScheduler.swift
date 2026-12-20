import Foundation
import ServiceManagement

/// Evaluates and manages macOS hourly scheduling options compatible with App Sandbox.
///
/// Design Rationale (verified for macOS 15 + Mac App Store Sandbox):
/// 1. `BGTaskScheduler` (BackgroundTasks) is primarily designed for iOS/iPadOS/tvOS/watchOS; on macOS
///    it does not replace energy-aware desktop periodic scheduling.
/// 2. `NSBackgroundActivityScheduler` (Primary) is Mac App Store sandbox-safe, energy-aware, and runs
///    reliably while the app (or Menu Bar companion) is open.
/// 3. `SMAppService.agent(plistName:)` (Optional) lets users enable an embedded LaunchAgent in
///    `Contents/Library/LaunchAgents/` (macOS 13+), subject to Mac App Store review justification.
public enum SchedulingStrategy: String, Codable, Sendable, CaseIterable {
    case backgroundActivityScheduler = "ns_background_activity"
    case smAppServiceLaunchAgent = "sm_app_service_agent"

    public var displayName: String {
        switch self {
        case .backgroundActivityScheduler:
            return "NSBackgroundActivityScheduler（App 運行期間，建議）"
        case .smAppServiceLaunchAgent:
            return "SMAppService LaunchAgent（背景常駐，需系統核准）"
        }
    }

    public var limitationSummary: String {
        switch self {
        case .backgroundActivityScheduler:
            return "符合 Mac App Store 沙盒規範且省電；僅在 App 或選單列圖示保持開啟時每小時觸發（系統可能依電量微調時間）。"
        case .smAppServiceLaunchAgent:
            return "可於 App 關閉時由 launchd 每小時喚醒執行；使用者需在「系統設定 → 登入項目與延伸功能」核准，上架審核需說明背景必要性。"
        }
    }
}

public struct ScheduleWindowEvaluation: Sendable, Hashable {
    public let shouldRun: Bool
    public let nextRunAt: Date
    public let remainingSeconds: TimeInterval

    public init(shouldRun: Bool, nextRunAt: Date, remainingSeconds: TimeInterval) {
        self.shouldRun = shouldRun
        self.nextRunAt = nextRunAt
        self.remainingSeconds = remainingSeconds
    }
}

public enum ScheduleEvaluator: Sendable {
    public static let defaultInterval: TimeInterval = 3600 // 1 hour

    public static func evaluate(
        lastRunAt: Date?,
        now: Date = Date(),
        interval: TimeInterval = defaultInterval,
        minimumAllowedInterval: TimeInterval = 900
    ) -> ScheduleWindowEvaluation {
        let clampedInterval = max(interval, minimumAllowedInterval)
        guard let lastRunAt else {
            return ScheduleWindowEvaluation(
                shouldRun: true,
                nextRunAt: now.addingTimeInterval(clampedInterval),
                remainingSeconds: 0
            )
        }

        let elapsed = max(0, now.timeIntervalSince(lastRunAt))
        if elapsed >= clampedInterval {
            return ScheduleWindowEvaluation(
                shouldRun: true,
                nextRunAt: now.addingTimeInterval(clampedInterval),
                remainingSeconds: 0
            )
        }

        let remaining = clampedInterval - elapsed
        return ScheduleWindowEvaluation(
            shouldRun: false,
            nextRunAt: lastRunAt.addingTimeInterval(clampedInterval),
            remainingSeconds: remaining
        )
    }
}

@MainActor
public final class HourlyScheduler {
    public static let launchAgentPlistName = "com.ymlego.viralcut.hourly.plist"
    public static let activityIdentifier = "com.ymlego.viralcut.hourly-radar"

    private var activity: NSBackgroundActivityScheduler?
    private var lastRunAt: Date?
    public private(set) var isRunning = false
    public private(set) var strategy: SchedulingStrategy = .backgroundActivityScheduler
    public private(set) var nextRunDate: Date?

    public init() {}

    public func start(
        strategy: SchedulingStrategy = .backgroundActivityScheduler,
        interval: TimeInterval = ScheduleEvaluator.defaultInterval,
        handler: @escaping @Sendable () async -> Void
    ) {
        stop()
        self.strategy = strategy

        let scheduler = NSBackgroundActivityScheduler(identifier: Self.activityIdentifier)
        scheduler.repeats = true
        scheduler.interval = max(interval, 900)
        scheduler.tolerance = 300
        scheduler.qualityOfService = .utility

        scheduler.schedule { [weak self] completion in
            Task {
                await handler()
                await MainActor.run {
                    let now = Date()
                    self?.lastRunAt = now
                    self?.nextRunDate = now.addingTimeInterval(max(interval, 900))
                }
                completion(.finished)
            }
        }

        self.activity = scheduler
        self.isRunning = true
        self.nextRunDate = Date().addingTimeInterval(max(interval, 900))
    }

    public func stop() {
        activity?.invalidate()
        activity = nil
        isRunning = false
        nextRunDate = nil
    }

    public func evaluateCurrentWindow(now: Date = Date()) -> ScheduleWindowEvaluation {
        ScheduleEvaluator.evaluate(lastRunAt: lastRunAt, now: now)
    }

    public func markCompleted(at date: Date = Date(), interval: TimeInterval = ScheduleEvaluator.defaultInterval) {
        lastRunAt = date
        nextRunDate = date.addingTimeInterval(max(interval, 900))
    }

    public func registerLaunchAgent() throws -> String {
        let service = SMAppService.agent(plistName: Self.launchAgentPlistName)
        try service.register()
        return launchAgentStatusDescription()
    }

    public func unregisterLaunchAgent() throws {
        let service = SMAppService.agent(plistName: Self.launchAgentPlistName)
        try service.unregister()
    }

    public func launchAgentStatusDescription() -> String {
        let service = SMAppService.agent(plistName: Self.launchAgentPlistName)
        switch service.status {
        case .notRegistered: return "未註冊"
        case .enabled: return "已啟用"
        case .requiresApproval: return "等待系統設定核准"
        case .notFound: return "找不到 plist（請確認 Bundle 內含 LaunchAgents）"
        @unknown default: return "未知狀態"
        }
    }
}
