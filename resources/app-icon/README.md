# App icon sources

`gen.py` generates every SVG here; edit it rather than the SVGs and run `python3 gen.py`.
The icon is Everforest A1 "Dwindle Mapa": the active space as a tall sage tile,
its neighbours as quiet cream outlines and one gold dot, on an Everforest dark
squircle (`#232a2e`/`#374145` background, sage `#a7c080`, cream `#d3c6aa`,
yellow `#dbbc7f`, purple `#d699b6` only as a micro-accent in the glow).
The avocado lives in the name only.

| File | Use |
|---|---|
| `abacamux-icon.svg` | App icon at 64 px and larger: squircle body inset x=56 w=400 on the 512 grid |
| `abacamux-icon-small.svg` | 16 and 32 pt slots at 1x and 2x: no inner window details, thicker neighbour outlines |
| `abacamux-icon-mono.svg` | Single-colour layer for macOS 26 Tinted: alpha carries the drawing, the system supplies the tint |
| `composer-background.svg` | Icon Composer layer 1: opaque full-bleed Everforest background |
| `composer-foreground.svg` | Icon Composer layer 2: the tiles, scaled to the full 1024 canvas |

`../Assets.xcassets/AppIcon.appiconset` holds PNGs rendered from the two
`abacamux-icon*` SVGs (small variant for the 16/32 pt slots, large for the
rest, each size rendered directly from SVG). Re-render them with a renderer
that supports SVG filters (for example CairoSVG or WebKit) after changing
the artwork. `site/assets/app-icon*.svg` are copies of the large/small SVGs.

Not yet done: an Icon Composer `.icon` bundle for macOS 26 appearances
(Default/Dark/Clear/Tinted). The mono and composer layers above are the
source assets for it; wiring the bundle into the XcodeGen project (and
dropping the legacy appiconset) is a separate step, so Tinted currently
falls back to the system's automatic treatment of the PNG icon.
