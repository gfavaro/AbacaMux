# AbacaMux core principles

AbacaMux organizes work into workspaces in one flat list, with the Mapa — a
fullscreen schematic overview, never screen capture — for finding and moving
that work. There is no sidebar; mapa-first is the identity. Its defining capability is bringing an entire workspace
to another display while retaining its windows and layout. Contributors should
evaluate changes against that workflow.

## As Mac-like as possible

When in doubt, do what macOS does (ADR-020). System shortcuts keep
their system meaning — Cmd-Tab switches apps and the Mapa gets out of
the way, Cmd+, opens Settings, Cmd+W closes the Mapa like a window,
Cmd+H hides, Cmd+Q quits, Esc cancels restoring focus — and in
Settings, Cmd+W/Esc close the window (first Esc clears search/text),
returning focus to where it was. Native menus with
standard key equivalents, native alerts, SF Symbols, system
accent by default, VoiceOver labels, Reduce Motion/Transparency and
Increase Contrast are part of the design, not polish. Window control
is the only permission — System & App Protection Override on macOS
27.3 and later, Accessibility before it, and never an assistive
entitlement AbacaMux has no claim to; the Mapa is schematic so it
never needs Screen Recording. A scoped Choose Apps grant is the
user's choice: tile the authorized apps, leave the rest alone, say
so clearly, and do not keep asking. A tiling convention that fights a macOS convention
loses, unless an ADR records the maintainer deciding otherwise.

## A workspace is a portable unit of work

Move the workspace with its tiled windows, floating windows, nested containers
and tab groups. Retain its identity. Adapt geometry to the
destination display's usable area and application minimum sizes without flattening
the layout or requiring the user to reconstruct it.

For example, a coding workspace on the laptop should be bringable to an external
display and back as one operation. Different display sizes can change pixel
positions; the organization of the work should survive.

## Selection and movement have different meanings

Ordinary selection preserves display ownership, including for hidden workspaces.
Selecting a workspace visible on another display focuses it there. Explicit move
and summon actions change ownership. A configured assignment (`workspace-to-monitor-force-assignment`)
holds while its display is connected, as in AeroSpace: the workspace shows only there, and moves elsewhere are refused.
The Mapa's explicit show-on-display actions are the relocation path.
Do not make ordinary navigation silently exchange workspaces between displays.

Keep destination displacement and source fallback behavior consistent with
`WorkspaceMonitorAssignment.swift`. Test both displays, including the workspace
that was already at the destination, rather than checking only the moved windows.

## Preserve organization and user choices

Persistent workspace identity, workspace labels, nested layouts and tab
groups are part of the product. Display policies and new layout algorithms must
respect them. A workspace label is not necessarily the internal command name.
Restart recovery should retain assignments and layout state; failures must not
silently discard the user's organization.

TOML owns behavior and appearance preferences. Settings edits the same configuration
that commands and reload consume. Session state and caches have separate ownership;
avoid a second preference store that can disagree with the configuration file.

## Native interaction, bounded work

Use the established AppKit/SwiftUI surfaces and accessible controls. Respect Reduce
Motion, Reduce Transparency and increased contrast. Validate UI changes through the
actual navigation destination, including keyboard use.

Prefer native events and coalesced, bounded work. Give asynchronous operations an
owner and cancellation or generation checks so old completions cannot affect a new
interaction. Keep geometry and policy testable separately from native side effects.
See [HACKING](../HACKING.md).

## The backend serves these behaviors

Today AbacaMux uses its own workspaces and parks hidden windows offscreen; these are
distinct from native macOS Spaces. That mechanism is the current implementation,
not the product's defining principle.

The experimental native Spaces backend lives in the separate SpaceMuxX project; AbacaMux has one backend.

## Evidence matters

Automated tests establish model and command behavior. Physical gestures, real
application Accessibility behavior, native compositing and display disconnects
need desktop validation. Report those separately and name what remains untested.
Preserve fork identity, user configuration and recovery data during development.

Start contributing with [CONTRIBUTING](../CONTRIBUTING.md). Implementation details
live in [HACKING](../HACKING.md), and test requirements in [Testing](TESTING.md).
