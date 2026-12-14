# Labs

Labs is where experimental, risky or strongly opinionated behavior lives:
explicit opt-in, off by default, never inferred from unrelated config.
Every Labs feature has a `[labs]` key, a Settings → Windows & Layout →
Labs toggle, schema/docs/starter entries and tests. Turning a Labs
feature off must restore the previous behavior exactly, and no Labs
feature may strand windows or break an existing config: when a feature
moves into Labs, existing opt-in use keeps it on until the Labs key is
set explicitly (Scrolling bindings, the legacy root
`focus-follows-mouse` and `enable-shake-to-toggle-tiling` keys).

Core, stable, default-used behavior does not belong in Labs, even when
it is opinionated. A feature that is already opt-in by construction —
its own off-by-default toggle, an explicit binding, a per-window rule,
a layout choice — is not double-gated. Gating something people already
rely on would change their behavior without their asking, which is the
opposite of what Labs is for.

## Current Labs features

| Key | What it does |
| --- | --- |
| `scrolling-minimap` | Scrolling strip layout, strip map and three-finger workspace swipes. Absent, existing Scrolling use keeps it on. |
| `swipe-scrub` | Switch pill follows the fingers and previews the target during a horizontal workspace swipe; swiping back cancels. |
| `center-floats` | `layout floating` centres the window on its display's visible rect, preserving its floating size. |
| `dim-inactive-displays` | Subtle dark wash over every display except the focused workspace's, when more than one display is connected. |
| `focus-follows-mouse` | Resting the pointer on a tile for about 150 ms focuses it, with floats, ScratchPad, menus, held buttons, Mission Control, the Mapa, Settings, HUDs, menu bar and Dock as exceptions. Absent, the legacy root key is read. |
| `shake-to-toggle-tiling` | Shaking a dragged window by its title bar toggles floating/tiling. Absent, an explicit legacy root `enable-shake-to-toggle-tiling = true` keeps it on; absent both, it is off. |

## Audit: what should and should not be Labs-gated

Reviewed 2026-12-14 against the philosophy above. "Gate" means move
behind a `[labs]` key, off by default.

| Feature | Gate? | Why |
| --- | --- | --- |
| Scrolling + minimap, swipe scrub, center-floats | Already | Experimental layout/gesture/visual behavior; the precedent. |
| Dim inactive displays, focus-follows-mouse | Gated (this change) | New/opinionated pointer and display behavior, off by default; focus-follows-mouse was already opt-in, so moving it changes nobody's default. |
| `agent` command | Label only | Experimental and now labelled as such in its help and the command docs, but agent workflows already call it; gating it off by default would break them with no config trace to infer from. Revisit if it ever gets a config surface. |
| HoverBar actions | No | Default discoverability surface for window actions, with its own hold/delay settings; gating would hide core actions. |
| Tabbed workspace / tab groups | No | A core layout choice beside dwindle/master/tiles, polished and in daily use. |
| Sticky windows | No | Opt-in per window (rule or `ctl sticky`); nothing happens until asked. Scrolling column pin is already inside Labs Scrolling. |
| Mouse warp (`move-mouse`, `ctl warp`) | No | Explicit-only and off by default; opt-in by binding or callback. Already the Labs shape without the key. |
| Switch pill | No | Core switch feedback with its own `switch-pill = 'off'`; only the scrub preview is Labs. |
| Mapa and its gestures | No | The Mapa is the product identity; the vertical swipe is its primary trigger. `hover-trigger` is already off by default. |
| ScratchPad | No | Already opt-in via `scratchpad-enabled = false` by default; double-gating adds a second switch for one feature. |
| Dwindle | No | The default layout. |
| Leader/sequence modes | No | Opt-in config; no leader binding ships by default. |
| Hooks, callbacks, `subscribe`, State API | No | Automation surface scripts depend on; empty/inert until configured or invoked. |
| Solid chrome theme | No | An appearance choice; liquid glass is the default and solid is explicit opt-in. |
| Shake to toggle tiling | Gated (this change) | Opinionated gesture, now Labs and off by default by deliberate decision. An explicit legacy `enable-shake-to-toggle-tiling = true` keeps it on until the Labs key is set, so existing opt-ins do not silently break; configs that relied on the old default without writing the key now get it off. |
| Follow app activation, auto-add to tab group, borders, animations, window tabs | No | Default-on core behavior, each with its own setting; established and relied on. |
