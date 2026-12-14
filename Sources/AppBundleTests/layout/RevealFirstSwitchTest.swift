@testable import AppBundle
import XCTest

/// Reveal-first/park-after switch ordering and its rollback contract.
@MainActor
final class RevealFirstSwitchTest: XCTestCase {
    private struct RevealFailure: Error {}

    func testRevealRunsBeforePark() async throws {
        var order: [String] = []
        try await runRevealFirstWorkspaceSwitch {
            order.append("reveal")
        } park: {
            order.append("park")
        }
        XCTAssertEqual(order, ["reveal", "park"])
    }

    func testRevealFailureStillParksThenRethrows() async {
        var order: [String] = []
        do {
            try await runRevealFirstWorkspaceSwitch {
                order.append("reveal")
                throw RevealFailure()
            } park: {
                order.append("park")
            }
            XCTFail("reveal failure must propagate")
        } catch is RevealFailure {
            XCTAssertEqual(order, ["reveal", "park"],
                           "rollback parks outgoing so the desktop stays consistent with the model")
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testCancellationNeverParks() async {
        var parked = false
        do {
            try await runRevealFirstWorkspaceSwitch {
                throw CancellationError()
            } park: {
                parked = true
            }
            XCTFail("cancellation must propagate")
        } catch is CancellationError {
            XCTAssertFalse(parked, "a newer session owns the state; parking could park its target")
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testParkFailurePropagatesAfterReveal() async {
        var order: [String] = []
        do {
            try await runRevealFirstWorkspaceSwitch {
                order.append("reveal")
            } park: {
                order.append("park")
                throw RevealFailure()
            }
            XCTFail("park failure must propagate")
        } catch is RevealFailure {
            XCTAssertEqual(order, ["reveal", "park"])
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }
}
