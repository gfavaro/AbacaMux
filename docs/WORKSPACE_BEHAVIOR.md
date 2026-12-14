# Workspace behavior examples

These describe current behavior, not a ban on an explicitly requested change.
Swapping workspaces is explicit and opt-in (`move-workspace-to-monitor --swap`); ordinary moves never swap.
M is the main display, S a secondary display and T a third display. A, B and C are
workspaces. Unless stated otherwise, no forced assignment applies.

| Before and action | Expected result | Existing evidence |
| --- | --- | --- |
| A on M, B on S; ordinary selection of B requests M | B stays on S and receives focus there | `testSelectionFocusesWorkspaceOnItsExistingDisplay` |
| B hidden but owned by S; ordinary selection requests M | B activates on S; ownership is not inferred from the requesting display | `testHiddenWorkspaceSwitchKeepsItsOwningMonitor` in `WorkspaceCommandTest` |
| A on M, B on S, C on T; explicitly bring A to S | A becomes visible on S; M receives a fallback workspace; B is hidden and returns to M ownership where allowed; T retains C | `testExplicitOverrideBringsWorkspaceToDestinationWithoutSwapping` |
| A assigned to M in config; explicitly move A to T | Refused; nothing changes | `testOverrideRefusesToMoveAWorkspaceAssignedElsewhere` |
| A on M, B on S, C on T; `move-workspace-to-monitor --swap` A to S | A becomes visible on S, B becomes visible on M, T retains C; no fallback is left showing | `testSwapExchangesVisibleWorkspacesBetweenDisplays` |
| B assigned to S in config; swap A from M to S | Refused; both displays keep their workspaces | `testSwapRefusesWhenDisplacedWorkspaceIsAssignedToTarget` |
| C assigned to S in config; WinMuxX starts, then the user shows B on S, then selects C | C starts on S; B may replace it, C stays hidden on S, and selecting C shows it on S again. Moving or summoning C elsewhere is refused | `testStartupShowsAnAssignedWorkspaceWhichStaysOnItsDisplay` |
| C assigned to S in config; C hidden; select C from M | C shows on S | `testAssignedHiddenWorkspaceActivatesOnItsAssignedDisplay`, `testAnAssignedWorkspaceOpensOnItsDisplayFromAnyDisplay` |
| B on M; an assignment of B to T is added (reload) | B moves to T and keeps focus; M gets a fallback | `testAnAssignedWorkspaceShowingElsewhereMovesToItsDisplay` |
| B assigned to a display that is not connected | The assignment constrains nothing until it is | `testAnAssignmentToADisconnectedDisplayConstrainsNothing` |
| C assigned to S in config; WinMuxX restores a saved arrangement with B on S | B stays on S and C stays hidden there, unless Start workspaces on main display is on | `testARestoredWorldKeepsItsDisplaysWhereAssignmentsAllow` |
| Create a workspace in the Mapa (ghost, header button, Cmd+N) | A genuinely new empty workspace appears as a selected card with rename open and stays while empty — ghost/header button on M, Cmd+N on the selected card's display; it is never the retained blank slot, switches no display, survives reconciliation and restart, and Cmd+Z removes it while empty. Once a window joins it is ordinary | `MapaCreateWorkspaceTest` |
| Activate a Mapa card for a workspace on another display | The card focuses the workspace on its owning display; assigning it to a display in the Mapa explicitly relocates it | `MapaPanel.swift`; `MapaTest` |
| Disconnect and reconnect a display | Reconcile valid active viewports and preserve surviving display history; do not promise physical restoration beyond tested behavior | `testDisconnectAndReconnectPreservesSurvivingDisplayHistory`; desktop checks still required |
| B on S; S disconnects and reconnects, possibly elsewhere in the arrangement | S shows B again, matched by display UUID; if the user showed B elsewhere meanwhile, B stays there and S gets a fallback | `testReconnectedDisplayShowsItsWorkspaceAgainEvenWhenRearranged`, `testReconnectedDisplayLeavesItsWorkspaceWhereTheUserShowedItMeanwhile` |
| A on M, B on S; M and S swap positions in the arrangement | Each display keeps its workspace | `testDisplaysThatSwapPositionsKeepTheirOwnWorkspaces` |
| A on M, B on S; S disconnects and the user swipes on M before the topology settles | B is hidden at once, so the swipe can show it on M; when S returns, B stays on M and S gets a fallback | `testSwipeRightAfterUnplugCanShowTheDisplaysWorkspaceWhichThenStaysAndTheStaleDeadlineDoesNothing` |
| A window of hidden C is missing after sleep or lock; the user selects B, then the window reappears | It returns to C, not the focused B; B stays selected | `testSelectionWhileWindowIsMissingKeepsItsWorkspaceAndTheSelection` |

Unnamed test classes above refer to `Sources/AppBundleTests/command/MonitorWorkspaceNavigationTest.swift`.
`WorkspaceCommandTest.swift` is in that directory. `MapaTest.swift`
is under `Sources/AppBundleTests/ui`; Mapa source is under `Sources/AppBundle/ui/mapa`.

Bringing A back is another explicit move. It does not imply that displaced B
automatically becomes visible on S; only `--swap` exchanges the two visible
workspaces. Consult `Sources/AppBundle/tree/WorkspaceMonitorAssignment.swift`
for fallback, swap and assignment policy.

## Preservation and desktop checks

Retain workspace identity, nested organization, tab membership
and floating-window membership. Pixel coordinates can change to fit usable display
area and application minimum sizes. Check the live root and reachable descendants,
source fallback, displaced owner and unaffected display.

On the desktop, move a populated workspace between unequal displays and back.
Inspect focus, tab interaction and floating windows. Exercise startup assignment
and disconnect/reconnect when affected. Model tests do not establish native
Accessibility behavior or physical display restoration.

### Workspace numbers

A numbered workspace receives its position among numbered workspaces when reordered;
lettered workspaces keep their letter and do not consume a number. Configured fixed
numbers stay reserved, and custom labels stay with their workspaces. A display move
keeps the number. When WinMuxX collects an empty automatic workspace, it closes
the number gap when no fixed workspaces are configured. Fixed workspaces
keep their assigned slots. Explicit deletion frees a number. Numbers are
saved across restarts. If an older workspace label and
a numeric shortcut disagreed, the existing shortcut destination determines the
number after upgrade.

Numbers are positional (ADR-017): there is no Change Number override. To change
a workspace's number, reorder it in the Mapa (drag its card header, or
`move-workspace-order`); numbers follow presentation order. Configured persistent
workspaces keep their fixed slot and cannot be crossed or displaced by a reorder.

The Mapa follows the user-defined workspace order. Workspace pickers, swipes,
and Next and Previous follow shortcut order. Numeric Go shortcuts come first in numeric order, followed by letter
shortcuts alphabetically. Without a Go shortcut, the workspace's number or
label supplies the order. A custom display label does not override its shortcut.
