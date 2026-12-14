# Generates the AbacaMux app icon sources. Run from this directory: python3 gen.py
# Everforest A1 "Dwindle Mapa": the active space as a tall sage tile, its
# neighbours as quiet cream outlines, one gold dot. Avocado lives in the
# name only. Palette: Everforest dark bg #232a2e/#374145, sage #a7c080,
# cream #d3c6aa, yellow #dbbc7f, purple #d699b6 as a micro-accent in the glow.
# Geometry is on a 512 grid; the squircle body is inset x=56 w=400 rx=94.

DEFS = """  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#374145"/><stop offset="1" stop-color="#232a2e"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.28" cy="0.16" r="0.85">
      <stop offset="0" stop-color="#a7c080" stop-opacity="0.26"/>
      <stop offset="0.55" stop-color="#d699b6" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="sage" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#c9dcab"/><stop offset="0.45" stop-color="#a7c080"/>
      <stop offset="1" stop-color="#74915a"/>
    </linearGradient>
    <linearGradient id="gold" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#e6cf9a"/><stop offset="1" stop-color="#b89b5e"/>
    </linearGradient>
    <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#ffffff" stop-opacity="0.14"/>
      <stop offset="0.42" stop-color="#ffffff" stop-opacity="0"/>
    </linearGradient>
    <filter id="shadow" x="-30%" y="-30%" width="160%" height="160%">
      <feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000000" flood-opacity="0.35"/>
    </filter>
    <clipPath id="clip"><rect x="56" y="56" width="400" height="400" rx="94"/></clipPath>
  </defs>"""

def tiles(small=False):
    # Active tile + two neighbours; the small variant drops the inner
    # window details and thickens the neighbour outlines for 16/32 pt.
    stroke = 4 if small else 2
    fill1 = "rgba(237,227,194,0.20)" if small else "rgba(237,227,194,0.13)"
    fill2 = "rgba(237,227,194,0.14)" if small else "rgba(237,227,194,0.08)"
    out = [f"""    <g filter="url(#shadow)">
      <rect x="150" y="170" width="122" height="172" rx="20" fill="url(#sage)"/>
      <rect x="286" y="170" width="76" height="80" rx="17" fill="{fill1}" stroke="rgba(237,227,194,0.28)" stroke-width="{stroke}"/>
      <rect x="286" y="262" width="76" height="80" rx="17" fill="{fill2}" stroke="rgba(237,227,194,0.20)" stroke-width="{stroke}"/>
    </g>"""]
    if not small:
        out.append("""    <rect x="172" y="194" width="52" height="10" rx="5" fill="rgba(237,227,194,0.85)"/>
    <rect x="172" y="218" width="78" height="44" rx="10" fill="rgba(35,42,46,0.28)"/>
    <rect x="172" y="276" width="78" height="44" rx="10" fill="rgba(237,227,194,0.22)"/>""")
    out.append(f'    <circle cx="324" cy="302" r="{12 if small else 9}" fill="url(#gold)"/>')
    return "\n".join(out)

def legacy(small=False):
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" role="img">
{DEFS}
  <g clip-path="url(#clip)">
    <rect x="56" y="56" width="400" height="400" rx="94" fill="url(#bg)"/>
    <rect x="56" y="56" width="400" height="400" fill="url(#glow)"/>
{tiles(small)}
    <rect x="56" y="56" width="400" height="400" rx="94" fill="url(#sheen)"/>
  </g>
  <rect x="57" y="57" width="398" height="398" rx="93" fill="none" stroke="rgba(237,227,194,0.16)" stroke-width="2"/>
</svg>
"""

def composer_background():
    return """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#374145"/><stop offset="1" stop-color="#232a2e"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.28" cy="0.16" r="0.85">
      <stop offset="0" stop-color="#a7c080" stop-opacity="0.26"/>
      <stop offset="0.55" stop-color="#d699b6" stop-opacity="0"/>
    </radialGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#bg)"/>
  <rect width="1024" height="1024" fill="url(#glow)"/>
</svg>
"""

def composer_foreground():
    # Tiles only, scaled from the 512 grid so the squircle body (x=56 w=400)
    # maps onto the full 1024 Icon Composer canvas; the system masks it.
    scale = 1024 / 400
    offset = -56 * scale
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
{DEFS}
  <g transform="translate({offset:.2f} {offset:.2f}) scale({scale:.4f})">
{tiles()}
  </g>
</svg>
"""

def mono():
    # Single-colour layer for macOS 26 Tinted: alpha carries the drawing,
    # the system supplies the tint. Same 1024-canvas transform as the
    # composer foreground so the Tinted rendition lines up with Default.
    scale = 1024 / 400
    offset = -56 * scale
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img">
  <g transform="translate({offset:.2f} {offset:.2f}) scale({scale:.4f})">
  <rect x="150" y="170" width="122" height="172" rx="20" fill="#ffffff"/>
  <rect x="286" y="170" width="76" height="80" rx="17" fill="#ffffff" fill-opacity="0.38"/>
  <rect x="286" y="262" width="76" height="80" rx="17" fill="#ffffff" fill-opacity="0.24"/>
  <circle cx="324" cy="302" r="9" fill="#ffffff" fill-opacity="0.9"/>
  </g>
</svg>
"""

if __name__ == "__main__":
    open("abacamux-icon.svg", "w").write(legacy())
    open("abacamux-icon-small.svg", "w").write(legacy(small=True))
    open("abacamux-icon-mono.svg", "w").write(mono())
    open("composer-background.svg", "w").write(composer_background())
    open("composer-foreground.svg", "w").write(composer_foreground())
