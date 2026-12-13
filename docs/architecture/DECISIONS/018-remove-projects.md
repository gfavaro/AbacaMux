# ADR-018: Remove projects; one flat workspace list

Status: Accepted (maintainer decision, 2026-12-13). Supersedes the
project-based parts of ADR-001, ADR-013, ADR-014 and ADR-015 and the
project-first framing in PRINCIPLES.md.

## Context

WinMuxX inherited a project-based, sidebar-first model: projects grouped
workspaces, the sidebar paged between projects with dots, swipes, a
project menu, per-project numbering, rename/color/delete, cross-project
search and a split browse mode. The maintainer uses a single Default
project and does not use the feature, and is simplifying the fork back
toward WinMux/AeroSpace upstream while keeping his corrections
(Dwindle, explicit external-monitor workspace choice, macOS UI,
HoverBar, tray actions, ScratchPad, Settings GUI, tabbed workspaces).

An audit found "project" in 149 Swift files with 1,985 mentions:
`Workspace.projectId`, the registry's per-project order, viewport
last-active maps, frozen restart state, the sidebar snapshot/model,
CLI commands, config keys, starter bindings and many tests. The
sidebar-first presentation order itself is stored per project, so a
full internal excision would rewrite ordering, restore, drag/drop and
numbering in one change — large and risky, with no user-visible gain
over removing the feature surface.

## Decision

Minimal-projects: one implicit internal container, no user-facing
projects.

- The sidebar is one flat workspace list. Pager, dots, swipe, project
  menu, rename/color/delete, cross-project search, split browse and
  project numbering are gone.
- The registry coerces every workspace into the single Default
  container. Non-Default projects can no longer be created or
  registered; legacy state folds into the flat list (below).
- `project` and `move-node-to-project` remain as legacy CLI stubs:
  they parse (old bindings and scripts still load) and fail with a
  clear message. Starter project bindings are removed.
- `workspace-sidebar.project-labels` / `project-colors` still parse
  and are ignored. `winmuxx doctor` warns about non-Default entries
  and about bindings running the legacy commands. The starter
  Default label/color seed is tolerated silently.
- The public state snapshot no longer exposes `projects` or a
  workspace `projectId`.

Internal plumbing remains: `WorkspaceProjectId`, `Workspace.projectId`,
the single container's `workspaceOrder`, `WorkspaceScope`, and the
frozen-state `projectId` field. They now hold the flat list's order
and restore data, not a feature. Renaming/excising them is a possible
later mechanical change, deliberately not bundled with the behavior
change.

## Migration

- Default-project workspaces restore exactly: names, order, numbers,
  windows, display ownership.
- Workspaces saved under another project fold into the flat list
  after the Default workspaces, grouped by their old project in
  first-appearance order, preserving relative order, names and
  windows. Their saved numbers are dropped; numbering is positional
  (ADR-017), so folded automatic workspaces renumber by position.
- No workspace or window is dropped by folding.

## Alternatives

- Full internal excision now: rejected as huge/risky (see audit);
  it would rewrite order/restore/numbering for no visible gain.
- Keep the multi-project engine dormant behind the flat UI: rejected;
  saved state or config could resurrect projects the UI cannot show
  or manage.

## Consequences and risks

- Configs with project bindings keep loading; those keys error
  clearly when pressed until removed, and doctor warns.
- Scripts using `project` / `move-node-to-project` fail clearly;
  `move-node-to-workspace` is the replacement.
- Sidebar layout, multi-display behavior and restore with real
  workspaces need manual validation after install; automated tests
  cover folding, legacy CLI/config warnings and the flat list logic.
