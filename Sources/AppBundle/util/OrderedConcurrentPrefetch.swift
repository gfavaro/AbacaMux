import Foundation

/// Concurrent reads, ordered consumption.
///
/// Refresh stages that reconcile the tree have two different ordering needs:
///
/// - The Accessibility reads behind them are independent per application. Each
///   app answers on its own AX thread, so a slow or unresponsive app must not
///   delay reads from every other app.
/// - The tree mutations that consume those reads are not independent. They run
///   on the main actor in a deliberate order (workspace order, then window
///   order), and later mutations observe the tree earlier ones left behind.
///
/// This type separates the two: `prefetch` starts every read immediately, and
/// `value(for:)` is awaited later, in the consumer's order. A read that
/// finishes early simply waits; a slow read delays only its own consumer, not
/// the reads behind it.
///
/// Invariants the caller still owns:
///
/// - Reads must be observations, not mutations. Anything a read records must
///   be generation-guarded by the caller (see the native-state observation
///   tokens in `Window`), because a prefetched value can be older than the
///   moment it is consumed.
/// - Consumption revalidates before mutating: parent, workspace and token
///   checks happen at consumption time, never at prefetch time.
/// - One key, one read. Prefetching the same key twice keeps the first read,
///   so a window that appears in two groups of one pass is observed once and
///   both consumers see the same observation.
///
/// Cancellation: cancelling the consuming task cancels the read it is waiting
/// on, and `cancelAll()` (call it from a `defer`) cancels every read that has
/// not been consumed yet, so a superseded refresh never leaves AX work queued
/// behind the session that replaced it. Reads already running on an app's AX
/// thread finish or time out there; cancellation only skips what has not
/// started and drops the result.
@MainActor
final class OrderedConcurrentPrefetch<Key: Hashable, Value: Sendable> {
    private var tasks: [Key: Task<Value, any Error>] = [:]

    /// Starts `read` now unless this key already has a read in flight.
    /// The read inherits the caller's task-local values (the per-refresh AX
    /// read budget, the refresh session event), exactly as a structured child
    /// task would.
    func prefetch(_ key: Key, _ read: @escaping @MainActor () async throws -> Value) {
        guard tasks[key] == nil else { return }
        tasks[key] = Task { @MainActor in try await read() }
    }

    /// Whether a read was started for `key`. Cached observations that need no
    /// read simply never prefetch, and consumers fall back to the cache.
    func hasPrefetched(_ key: Key) -> Bool { tasks[key] != nil }

    /// Awaits the read for `key`, or returns nil when nothing was prefetched.
    /// Errors surface here, at consumption time and in consumption order, not
    /// when the read happened to fail.
    func value(for key: Key) async throws -> Value? {
        guard let task = tasks[key] else { return nil }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Cancels every read not yet consumed. Cancelling a finished read is a
    /// no-op, so callers can defer this unconditionally.
    func cancelAll() {
        for task in tasks.values { task.cancel() }
    }
}
