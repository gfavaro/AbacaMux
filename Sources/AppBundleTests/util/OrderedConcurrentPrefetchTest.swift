@testable import AppBundle
import XCTest

/// The contract behind concurrent AX reads with ordered tree mutation:
/// reads overlap, consumption order is the caller's, one key is read once,
/// and cancellation reaches reads nobody consumed.
@MainActor
final class OrderedConcurrentPrefetchTest: XCTestCase {
    @MainActor
    private final class Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private(set) var isOpen = false
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { continuation = $0 }
        }
        func open() {
            isOpen = true
            continuation?.resume()
            continuation = nil
        }
    }

    func testSlowReadDoesNotBlockLaterReads() async throws {
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        let gate = Gate()
        defer { gate.open(); prefetch.cancelAll() }
        prefetch.prefetch("slow") {
            await gate.wait()
            return 1
        }
        prefetch.prefetch("fast") { 2 }

        // The fast read completes and is consumable while the slow one is
        // still in flight: a slow app delays only its own consumer.
        let fast = try await prefetch.value(for: "fast")
        XCTAssertEqual(fast, 2)
        gate.open()
        let slow = try await prefetch.value(for: "slow")
        XCTAssertEqual(slow, 1)
    }

    func testSameKeyIsReadOnceAndFirstReadWins() async throws {
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        var reads = 0
        prefetch.prefetch("window") {
            reads += 1
            return 1
        }
        prefetch.prefetch("window") {
            reads += 1
            return 2
        }
        let value = try await prefetch.value(for: "window")
        XCTAssertEqual(value, 1)
        XCTAssertEqual(reads, 1, "a window in two groups of one pass is observed once")
    }

    func testMissingKeyConsumesAsNil() async throws {
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        let value = try await prefetch.value(for: "never-prefetched")
        XCTAssertNil(value)
        XCTAssertFalse(prefetch.hasPrefetched("never-prefetched"))
    }

    func testErrorSurfacesAtConsumptionAndSparesOtherReads() async throws {
        struct ReadFailed: Error {}
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        prefetch.prefetch("broken") { throw ReadFailed() }
        prefetch.prefetch("healthy") { 3 }

        let healthy = try await prefetch.value(for: "healthy")
        XCTAssertEqual(healthy, 3)
        do {
            _ = try await prefetch.value(for: "broken")
            XCTFail("the broken read must throw at consumption time")
        } catch is ReadFailed {
            // Expected: the failure belongs to its own consumer only.
        }
    }

    func testCancelAllCancelsUnconsumedReads() async throws {
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        let started = expectation(description: "read started")
        var observedCancellation = false
        prefetch.prefetch("pending") {
            started.fulfill()
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                observedCancellation = true
                throw error
            }
            return 1
        }
        await fulfillment(of: [started], timeout: 2)
        prefetch.cancelAll()
        do {
            _ = try await prefetch.value(for: "pending")
            XCTFail("a cancelled read must not deliver a value")
        } catch is CancellationError {
            XCTAssertTrue(observedCancellation)
        }
    }

    func testCancellingTheConsumerCancelsItsRead() async throws {
        let prefetch = OrderedConcurrentPrefetch<String, Int>()
        let started = expectation(description: "read started")
        var observedCancellation = false
        prefetch.prefetch("pending") {
            started.fulfill()
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                observedCancellation = true
                throw error
            }
            return 1
        }
        await fulfillment(of: [started], timeout: 2)
        let consumer = Task { @MainActor in try await prefetch.value(for: "pending") }
        consumer.cancel()
        do {
            _ = try await consumer.value
            XCTFail("a cancelled consumer must not receive a value")
        } catch is CancellationError {
            XCTAssertTrue(observedCancellation, "consumer cancellation must reach the read")
        }
    }
}
