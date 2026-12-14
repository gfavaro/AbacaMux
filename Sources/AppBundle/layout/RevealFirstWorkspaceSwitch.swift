import Foundation

/// Reveal-first switch ordering: incoming windows are revealed and laid
/// out before outgoing windows park, so a switch never flashes the empty
/// desktop the old park-first order showed between the two phases. The
/// outgoing windows cover the incoming ones until they park, which is
/// the same perceived completion point without the gap.
///
/// Rollback: a reveal that fails for a reason other than cancellation
/// still parks the outgoing workspaces before the error propagates, so
/// the desktop stays consistent with the model (active workspace
/// showing, hidden workspaces hidden) and the next refresh retries the
/// reveal — the same repair-on-next-refresh contract the rest of the
/// session machinery relies on. Cancellation means a newer session owns
/// the state; parking here could park its target, so it never parks.
@MainActor
func runRevealFirstWorkspaceSwitch(reveal: @MainActor () async throws -> Void,
                                   park: @MainActor () async throws -> Void) async throws {
    do {
        try await reveal()
    } catch is CancellationError {
        throw CancellationError()
    } catch {
        try? await park()
        throw error
    }
    try await park()
}

