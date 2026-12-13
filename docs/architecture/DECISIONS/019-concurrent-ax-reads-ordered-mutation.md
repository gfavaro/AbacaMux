# ADR-019: Concurrent AX reads, ordered tree mutation

Status: Accepted (maintainer decision, 2026-12-13: port upstream AeroSpace's
concurrent Accessibility design). Builds on ADR-005 (refresh scheduling) and
the reliability rules in [RELIABILITY.md](../../RELIABILITY.md).

## Context

The Accessibility API is a synchronous Mach message to the target app, and
each app answers on its own main thread. One busy or hung app therefore
stalls every AX request queued behind it, no matter how fast the other apps
are. Upstream AeroSpace's answer (its thread-per-application work) is a
dedicated thread with its own run loop per application: AX objects are
created, used and destroyed on that app's thread (`ThreadGuardedValue`, a
task-local thread token), jobs are cancellable, superseded frame writes are
cancelled, registration of one pid is shared through a latch, and a refresh
fans out one task per app and collects the results before mutating the tree
on the main actor.

WinMuxX already inherited that foundation and hardened it: per-app
`AxAppThread`s, a 1 s messaging timeout (250 ms for the focused-window
query), a per-refresh `AXReadBudget` that stops asking an app that answered
`cannotComplete`, a 1.5 s per-app refresh deadline that preserves the app's
current windows instead of garbage-collecting them, per-app registration
tasks in the refresh barrier, and generation tokens that discard stale
native-state observations.

What remained sequential was orchestration above that foundation.
`normalizeLayoutReason` ran one workspace at a time: it started a
workspace's native-state reads, waited for all of them, mutated, and only
then started the next workspace's reads. A slow app in an early workspace
delayed reads for every later workspace even though those reads are
independent. `validateStillPopups` awaited each popup's heuristic read
before starting the next. And the opt-in work metrics could time a whole
refresh session but not say which stage of it was slow.

## Decision

Separate reading from mutating, everywhere the two are separable:

- `OrderedConcurrentPrefetch` starts independent AX reads immediately and
  hands each result to its consumer later, in the consumer's order. One key
  is read once per pass, errors surface at consumption time, cancelling the
  consumer cancels its read, and `cancelAll()` from a `defer` cancels reads
  a superseded session never consumed.
- `normalizeLayoutReason` prefetches native-state observations for all
  workspaces and the minimized container together, then mutates workspace
  by workspace, window by window, in the original order.
  `validateStillPopups` prefetches heuristic reads the same way and keeps
  relayout/detection sequential in container order.
- Consumption revalidates, always: parent, workspace membership and the
  observation generation token are checked when a value is consumed, not
  when it was read. A prefetched observation that an AX event invalidated
  in the meantime is discarded and re-read fresh before any mutation, which
  is the same guard the per-workspace barrier relied on.
- Stage instrumentation: the opt-in `RuntimeWorkMetrics` gains
  `refreshBarrier`, `normalizeLayoutReason`, `popupValidation` and
  `layoutWorkspaces` samples via `measuredRuntimeStage`. No clock work runs
  when nobody is recording, and cancellation records no sample.

Ordering invariants this preserves:

- Tree mutation stays on the main actor, in workspace/window order; a later
  mutation observes the tree earlier mutations left behind.
- Window registration keeps its atomic synchronous insert: concurrent
  registration of the same window id returns the existing node instead of
  duplicating it, and a window confirmed closed during its reads is never
  inserted.
- An unanswered app loses only its own step (`cannotComplete` is unknown,
  never evidence a window vanished or changed state); its windows keep
  their tree position and the next refresh retries.
- Parking hidden workspaces still completes before revealing visible ones,
  and layout still applies frames in tree order (see below).

## Alternatives

- Full upstream parity in one change, including concurrent frame writes in
  parking/reveal/`layoutRecursive`: rejected for this slice. Those paths
  interleave reads, writes, focus and MRU bookkeeping, and their ordering
  is load-bearing (park before reveal, tab groups, fullscreen targets,
  frame-recovery confirmation). They need their own design and desktop
  validation, not a drive-by fan-out.
- Await all reads, then mutate everything: rejected. It would make the
  first workspace's mutation wait for the slowest app anywhere, where
  ordered consumption lets early workspaces proceed as soon as their own
  reads land.
- Per-window tasks inside one app: rejected. The app answers on one thread;
  extra tasks only queue there and add scheduling noise. Concurrency is
  per application, never within one.

## Consequences and risks

- A read error in a later workspace now surfaces after earlier workspaces
  have mutated, where before that workspace's reads had not started.
  Mutations are idempotent reconciliation and the next refresh repairs any
  remainder; an unanswered app still only loses its own step.
- Prefetched observations can be older at consumption than they were under
  the per-workspace barrier. The generation-token guard plus the
  fresh-re-read-before-mutation rule bound that staleness; a value whose
  token no longer matches is never mutated from.
- More AX reads are in flight at once, bounded by the number of windows
  with invalidated native state and by the per-refresh read budget, which
  still cuts off an app at its first `cannotComplete`.

## What remains sequential, deliberately

- Parking, reveal and `layoutRecursive` frame writes (ordering above).
- Window registration within one app, including restart/frozen-world
  matching and `tryOnWindowDetected` rules: placement order within an app
  is user-visible.
- `doctor` probes and other diagnostics: one app at a time is a feature
  there, keeping a slow app to one diagnostic timeout.

The stage metrics exist to measure those paths before any of them is
parallelized. Automated tests cover the prefetch contract, cross-workspace
read overlap, unanswered-app isolation and stage recording; real
unresponsive-app behavior still needs desktop validation.
