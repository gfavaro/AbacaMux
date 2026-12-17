# ADR-021: Slot workspace numbering (every workspace counts)

Status: Accepted. Supersedes ADR-017's mixed-set behavior (automatic-only
numbering, explicit/persistent names reserving nothing). ADR-017's core
stands: one registry order, numbers derived live, no stored number.

## Problem

ADR-017 numbered only automatic workspaces. A labeled, lettered,
explicit, or persistent workspace consumed no number, so mixed sets
displayed repeated or out-of-sequence numbers and `workspace 2` did not
necessarily reach the second workspace in the list. The maintainer's
model is simpler: one ordered array of workspaces; the number is the
address (slot), not identity. Moving the seventh workspace to slot 2
must make `alt-2` reach it.

## Decision

- **The slot array** is the user-facing workspaces in presentation
  (registry) order. Every one consumes exactly one slot, whatever its
  naming style: automatic, explicit, letter, labeled, or persistent.
  Slot = index + 1, derived live, never stored as identity.
- **Display.** A custom label shows as written and travels with the
  workspace. An explicit non-numeric name (or letter, or named
  persistent workspace) shows verbatim and travels. A numeric name —
  automatic or persistent — displays its current slot
  (`Workspace <slot>`), not its internal/configured number.
- **Lookup.** A numeric target (`workspace 2`, `move-node-to-workspace
  2`, `summon-workspace 2`, an `alt-2` binding) resolves the slot only.
  A non-numeric target resolves by custom label first, then internal
  name, among user-facing workspaces. `workspace --name <name>` remains
  the identity-addressed form. A numeric-only custom label is ignored
  and numeric rename commits reset, so a label can never shadow a slot
  address. The only numeric target past the end that opens a new blank
  is slot count + 1.
- **Windows follow the object.** Parked/hidden windows are children of
  the live workspace; minimized origin stores the workspace ID. Drag
  reorder moves object and windows together; numbers re-derive.
- **Persistence saves the array.** Restart envelope and the
  closed-windows snapshot save workspaces in presentation order (the
  snapshot previously saved name order, which could append a restored
  workspace at the end). Restore rebuilds the saved order verbatim; a
  workspace only an older pending snapshot knows returns at its saved
  slot, not appended. `displayIndex`/`stableWorkspaceNumber` remain
  read-compatible and are now written as the slot, for downgrade.
- **Persistent workspaces** keep their configured names as identity and
  their fixed array position (reorder still refuses to cross or
  displace them), but a numeric persistent name displays and answers
  by its slot. Placement rules are unchanged: only a named persistent
  target is stable; a numeric target is a slot address that shifts on
  reorder, and doctor keeps warning about it.
- **Surfaces agree.** Mapa cards are the slot array in order; tray,
  pill, HoverBar, menus, and CLI targets use the slot. Machine-readable
  surfaces gain additive fields: agent snapshot workspaces are in slot
  order with `slot`, public state gains `slot`, doctor JSON gains
  `focusedWorkspaceSlot`, and `--format` gains `%{workspace-slot}` and
  `%{workspace-display-name}` (`%{workspace}` stays the internal name).

## Compatibility and migration

No config change and no schema break: existing order and labels are
preserved on first opening, numbers simply derive from position.
Behavior changes for mixed sets: a persistent `["1", "3", "5", "7"]`
config now displays 1, 2, 3, 4 and `workspace 3` reaches the workspace
named `"5"` (`--name 5` reaches it by identity). Scripts that treated
numeric targets as persistent names should switch to `--name` or named
persistent workspaces. Old snapshots restore in their saved order.

## Alternatives and trade-offs

- **ADR-017 automatic-only numbering:** upstream-faithful, but the
  second card is not always workspace 2 once a label or persistent
  name exists. Rejected by the maintainer: "if I move 7 to slot 2, I
  expect alt+2 to reach it."
- **Renumber internal names on reorder:** makes identity churn under
  labels, rules, and saved state for no user gain. Rejected; identity
  stays, address derives.

## Verification

`WorkspaceSlotNumberingTest` encodes the model (7→2 lookup, label
travels and resolves, numeric label cannot shadow a slot, parked and
minimized windows follow, snapshot/envelope order, undo inverse move,
swap displays keeps slots, prune/adjacent renumber). Naming, reorder,
presentation-order, persistent-config, and workspace-command suites
were updated to slot semantics. Live check: drag a card in the Mapa,
`alt-N` reaches the Nth card, restart keeps the order.
