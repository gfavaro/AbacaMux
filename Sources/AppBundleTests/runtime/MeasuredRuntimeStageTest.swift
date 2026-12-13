@testable import AppBundle
import XCTest

/// Stage timings attribute a slow refresh barrier to discovery, native-state
/// normalization, popup validation or layout. They are opt-in like every
/// other work metric, and cancellation records no sample.
@MainActor
final class MeasuredRuntimeStageTest: XCTestCase {
    func testStageRecordsOnlyWhileRecording() async throws {
        let metrics = RuntimeWorkMetrics.shared
        metrics.stop()
        let unrecorded = try await measuredRuntimeStage(.normalizeLayoutReason) { 1 }
        XCTAssertEqual(unrecorded, 1)
        XCTAssertNil(metrics.snapshot().operations["normalizeLayoutReason"])

        _ = metrics.start()
        defer { metrics.stop() }
        let recorded = try await measuredRuntimeStage(.normalizeLayoutReason) { 2 }
        XCTAssertEqual(recorded, 2)
        _ = try await measuredRuntimeStage(.refreshBarrier) { 3 }
        let snapshot = metrics.snapshot()
        XCTAssertEqual(snapshot.operations["normalizeLayoutReason"], 1)
        XCTAssertEqual(snapshot.operations["refreshBarrier"], 1)
        XCTAssertEqual(snapshot.failures, 0)
        XCTAssertNotNil(snapshot.latencyPercentilesMilliseconds["normalizeLayoutReason"]?["p50"])
    }

    func testFailedStageRecordsFailureAndRethrows() async throws {
        struct StageFailed: Error {}
        let metrics = RuntimeWorkMetrics.shared
        metrics.stop()
        _ = metrics.start()
        defer { metrics.stop() }
        do {
            _ = try await measuredRuntimeStage(.popupValidation) { () async throws -> Int in
                throw StageFailed()
            }
            XCTFail("the stage error must propagate")
        } catch is StageFailed {
            let snapshot = metrics.snapshot()
            XCTAssertEqual(snapshot.operations["popupValidation"], 1)
            XCTAssertEqual(snapshot.failures, 1)
        }
    }

    func testCancelledStageRecordsNoSample() async throws {
        let metrics = RuntimeWorkMetrics.shared
        metrics.stop()
        _ = metrics.start()
        defer { metrics.stop() }
        do {
            _ = try await measuredRuntimeStage(.layoutWorkspaces) { () async throws -> Int in
                throw CancellationError()
            }
            XCTFail("cancellation must propagate")
        } catch is CancellationError {
            XCTAssertNil(metrics.snapshot().operations["layoutWorkspaces"],
                         "routine supersession must not distort stage percentiles")
        }
    }
}
