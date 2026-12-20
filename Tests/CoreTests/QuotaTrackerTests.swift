import XCTest
@testable import ViralCutCore

final class QuotaTrackerTests: XCTestCase {
    func testDailySearchAndUploadBuckets() async throws {
        let tracker = QuotaTracker(defaults: nil, now: Date(timeIntervalSince1970: 1_800_000_000))
        try await tracker.consumeSearchCall(count: 24, now: Date(timeIntervalSince1970: 1_800_000_000))
        try await tracker.consumeUploadCall(count: 2, now: Date(timeIntervalSince1970: 1_800_000_000))

        let snap = await tracker.currentSnapshot(now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(snap.remainingSearchCalls, 76)
        XCTAssertEqual(snap.remainingUploadCalls, 98)
        XCTAssertEqual(snap.generalUnitsUsed, 200)
    }

    func testExceedingSearchLimitThrows() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let tracker = QuotaTracker(defaults: nil, now: now)
        do {
            try await tracker.consumeSearchCall(count: 101, now: now)
            XCTFail("Expected quotaExceeded error")
        } catch let error as ViralCutError {
            if case .quotaExceeded = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPacificMidnightRolloverResetsBuckets() async throws {
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        let day2 = day1.addingTimeInterval(86_400 * 2)
        let tracker = QuotaTracker(defaults: nil, now: day1)
        try await tracker.consumeSearchCall(count: 50, now: day1)

        let snap = await tracker.currentSnapshot(now: day2)
        XCTAssertEqual(snap.searchCallsUsed, 0)
        XCTAssertEqual(snap.remainingSearchCalls, 100)
    }
}
