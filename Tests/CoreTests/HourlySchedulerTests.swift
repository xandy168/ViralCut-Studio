import XCTest
@testable import ViralCutCore

final class HourlySchedulerTests: XCTestCase {
    func testFirstRunAlwaysExecutesImmediately() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let eval = ScheduleEvaluator.evaluate(lastRunAt: nil, now: now, interval: 3600)
        XCTAssertTrue(eval.shouldRun)
        XCTAssertEqual(eval.remainingSeconds, 0)
        XCTAssertEqual(eval.nextRunAt, now.addingTimeInterval(3600))
    }

    func testWithinIntervalDefersExecution() {
        let last = Date(timeIntervalSince1970: 1_800_000_000)
        let now = last.addingTimeInterval(1200) // 20 min later
        let eval = ScheduleEvaluator.evaluate(lastRunAt: last, now: now, interval: 3600)
        XCTAssertFalse(eval.shouldRun)
        XCTAssertEqual(eval.remainingSeconds, 2400, accuracy: 0.01)
    }

    func testElapsedIntervalTriggersExecution() {
        let last = Date(timeIntervalSince1970: 1_800_000_000)
        let now = last.addingTimeInterval(3605)
        let eval = ScheduleEvaluator.evaluate(lastRunAt: last, now: now, interval: 3600)
        XCTAssertTrue(eval.shouldRun)
        XCTAssertEqual(eval.remainingSeconds, 0)
    }

    func testMinimumIntervalClampProtectsQuota() {
        let last = Date(timeIntervalSince1970: 1_800_000_000)
        let now = last.addingTimeInterval(300) // 5 min later
        let eval = ScheduleEvaluator.evaluate(lastRunAt: last, now: now, interval: 60)
        XCTAssertFalse(eval.shouldRun)
        XCTAssertEqual(eval.remainingSeconds, 600, accuracy: 0.01)
    }
}
