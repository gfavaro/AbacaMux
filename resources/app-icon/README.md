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

`../AppIcon.icon` is the Icon Composer bundle wired into the XcodeGen
project (`project.yml`: explicit file reference, `ASSETCATALOG_COMPILER_APPICON_NAME`),
so actool compiles Default/Dark/Clear/Tinted renditions into `Assets.car`
plus a flattened `AppIcon.icns`. Its layers are `Assets/foreground.svg`
(copy of `composer-foreground.svg`) and `Assets/mono.svg` (copy of
`abacamux-icon-mono.svg`, swapped in for the Tinted appearance); keep the
copies in sync after regenerating. The legacy `AppIcon.appiconset` PNGs
were dropped (deployment target is macOS 26). `site/assets/app-icon*.svg`
are copies of the large/small SVGs. This folder is excluded from the app
bundle; it is source artwork only.
