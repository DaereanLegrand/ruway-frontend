#!/usr/bin/env python3
"""Generate Ruway icon candidates.

Family rule (from Samay/Hakuy): a square rotated 45°, nested, flat, no fuss.
Ruway's mark is black → red → black with theatre ornament used sparingly.

Every option is rendered at 4× and downsampled, so edges stay crisp. Each is
produced on both the stage-black and the parchment ground so the same mark can
be judged in both contexts.
"""

from __future__ import annotations

import math
import os
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

SS = 4                      # supersample factor
SIZE = 1024                 # final size
C = SIZE * SS               # working canvas
CX = CY = C / 2

# ── Brand colours ────────────────────────────────────────────────────────────
INK = (0x0B, 0x0A, 0x14)
BLACK = (0x00, 0x00, 0x00)
VELVET = (0x5C, 0x00, 0x00)     # deepest curtain red
RED = (0x8B, 0x00, 0x00)        # curtain red: reads as red, still theatrical
RED_BRIGHT = (0xB0, 0x12, 0x1A)
GILT = (0xC9, 0xA8, 0x4C)
CREAM = (0xF6, 0xEF, 0xE3)
GREY = (0x6A, 0x6A, 0x74)      # outer field: mid grey, 3.68:1 vs ink

OUT = Path(__file__).resolve().parent.parent.parent / "assets" / "icons" / "candidates"


def diamond(cx: float, cy: float, r: float) -> list[tuple[float, float]]:
    """A square rotated 45°: half-diagonal r."""
    return [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]


def poly(draw: ImageDraw.ImageDraw, pts, fill=None, outline=None, width=1):
    draw.polygon(pts, fill=fill)
    if outline is not None:
        draw.line(pts + [pts[0]], fill=outline, width=width, joint="curve")


def ground(which: str) -> Image.Image:
    return Image.new("RGB", (C, C), INK if which == "ink" else CREAM)


def finish(img: Image.Image) -> Image.Image:
    return img.resize((SIZE, SIZE), Image.LANCZOS)


# ── Options ──────────────────────────────────────────────────────────────────
def edge(d, pts, lit: bool, width=4):
    """The boundary of a black field. On the parchment ground the black edge is
    already crisp; on the ink ground it needs a gilt hairline, or the outer
    diamond disappears into the page."""
    if lit:
        d.line(pts + [pts[0]], fill=GILT, width=int(width * SS), joint="curve")


def opt_triptych(which: str) -> Image.Image:
    """Three flat diamonds: black, red, black. The plainest read of the brief."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    outer = diamond(CX, CY, 0.44 * C)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit, width=4)
    poly(d, diamond(CX, CY, 0.285 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.150 * C), fill=BLACK)
    return finish(img)


def opt_ring(which: str) -> Image.Image:
    """A thick red band between two black fields."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    outer = diamond(CX, CY, 0.44 * C)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    poly(d, diamond(CX, CY, 0.355 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.185 * C), fill=BLACK)
    return finish(img)


def opt_proscenium(which: str) -> Image.Image:
    """The black core is the stage opening; its top edge is a gilt arch.

    The arch lives INSIDE the core, so nothing floats outside the mark.
    """
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    outer = diamond(CX, CY, 0.44 * C)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    poly(d, diamond(CX, CY, 0.290 * C), fill=RED)
    core = 0.165 * C
    poly(d, diamond(CX, CY, core), fill=BLACK)

    # A gilt semicircle on the upper half of the core: the proscenium opening.
    r = core * 0.66
    d.pieslice([CX - r, CY - r, CX + r, CY + r], start=180, end=360,
               fill=GILT)
    # Re-cut a black inner band so the arch is a thick line, not a filled dome.
    r2 = r * 0.70
    d.pieslice([CX - r2, CY - r2, CX + r2, CY + r2], start=180, end=360,
               fill=BLACK)
    # Stage floor: a thin gilt rule under the arch.
    d.line([(CX - r, CY), (CX + r, CY)], fill=GILT, width=int(4 * SS))
    return finish(img)


def _tassel(d: ImageDraw.ImageDraw, x: float, y: float, s: float):
    """A cord with a gilt bead at each end."""
    d.line([(x, y), (x, y + s)], fill=GILT, width=int(2.6 * SS))
    bead = s * 0.30
    d.ellipse([x - bead, y + s - bead, x + bead, y + s + bead], fill=GILT)


def opt_tassel(which: str) -> Image.Image:
    """Triptych with three cords and beads hanging from the bottom vertex."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    R = 0.42 * C
    outer = diamond(CX, CY, R)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    poly(d, diamond(CX, CY, 0.275 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.145 * C), fill=BLACK)

    tip_y = CY + R * 0.995
    for dx, length in ((-0.048 * C, 0.030 * C), (0.0, 0.050 * C),
                       (0.048 * C, 0.030 * C)):
        _tassel(d, CX + dx, tip_y, length)
    return finish(img)


def opt_valance(which: str) -> Image.Image:
    """The red band's hem scallops, like the bottom of a valance.

    Built exactly with masks: the scallops are discs intersected with the red
    ring (band minus core), so they can only ever remove band, never touch the
    black fields on either side.
    """
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    outer = diamond(CX, CY, 0.44 * C)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    band = 0.290 * C
    poly(d, diamond(CX, CY, band), fill=RED)
    core = 0.165 * C
    poly(d, diamond(CX, CY, core), fill=BLACK)

    # ring = band minus core
    ring = Image.new("L", (C, C), 0)
    ImageDraw.Draw(ring).polygon(diamond(CX, CY, band), fill=255)
    inner = Image.new("L", (C, C), 0)
    ImageDraw.Draw(inner).polygon(diamond(CX, CY, core), fill=255)
    ring = ImageChops.subtract(ring, inner)

    # scallops = discs along the core's lower edges, clipped to the ring.
    # The radius must be a fraction of the SPACING between disc centres, or the
    # discs merge into one blob that eats the band.
    steps = 5
    edge_len = core * math.sqrt(2)
    bite = (edge_len / steps) * 0.46
    discs = Image.new("L", (C, C), 0)
    dd = ImageDraw.Draw(discs)
    for start, end in (
        ((CX - core, CY), (CX, CY + core)),
        ((CX, CY + core), (CX + core, CY)),
    ):
        for i in range(steps):
            tmid = (i + 0.5) / steps
            mx = start[0] + (end[0] - start[0]) * tmid
            my = start[1] + (end[1] - start[1]) * tmid
            dd.ellipse([mx - bite, my - bite, mx + bite, my + bite], fill=255)
    cut = ImageChops.multiply(ring, discs)

    img.paste(Image.new("RGB", (C, C), BLACK), (0, 0), cut)
    return finish(img)


def opt_frames(which: str) -> Image.Image:
    """Three stacked frames: black, a thin red frame, black — no page-coloured
    gaps, so the mark is the same object on either ground."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    outer = diamond(CX, CY, 0.44 * C)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    # Thin red frame.
    poly(d, diamond(CX, CY, 0.355 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.315 * C), fill=BLACK)
    # Inner black plate with a red pinstripe.
    poly(d, diamond(CX, CY, 0.205 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.170 * C), fill=BLACK)
    return finish(img)


def opt_fleurons(which: str) -> Image.Image:
    """Triptych with a gilt fleuron at each vertex — a theatre proscenium mark,
    sized so it still reads in a 60 px icon."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"
    R = 0.40 * C
    outer = diamond(CX, CY, R)
    poly(d, outer, fill=BLACK)
    edge(d, outer, lit)
    poly(d, diamond(CX, CY, 0.265 * C), fill=RED)
    poly(d, diamond(CX, CY, 0.140 * C), fill=BLACK)

    def fleuron(x, y, ang):
        stroke = int(5 * SS)
        reach = 0.052 * C
        for k in (-1, 0, 1):
            a = ang + k * 0.46
            x2 = x + math.cos(a) * reach
            y2 = y + math.sin(a) * reach
            d.line([(x, y), (x2, y2)], fill=GILT, width=stroke)
            d.ellipse([x2 - 0.010 * C, y2 - 0.010 * C,
                       x2 + 0.010 * C, y2 + 0.010 * C], fill=GILT)
        d.ellipse([x - 0.008 * C, y - 0.008 * C,
                   x + 0.008 * C, y + 0.008 * C], fill=GILT)

    for (px, py), ang in (
        ((CX, CY - R), -math.pi / 2),
        ((CX + R, CY), 0.0),
        ((CX, CY + R), math.pi / 2),
        ((CX - R, CY), math.pi),
    ):
        fleuron(px, py, ang)
    return finish(img)


OPTIONS = [
    ("1-triptych", "Triptych", "Tres rombos planos: negro, rojo, negro.", opt_triptych),
    ("2-ring", "Anillo", "Banda roja gruesa entre dos campos negros.", opt_ring),
    ("3-proscenium", "Proscenio", "Núcleo negro con un solo arco dorado.", opt_proscenium),
    ("4-tassel", "Borlas", "Triptych con tres borlas colgando del vértice.", opt_tassel),
    ("5-valance", "Festones", "Borde inferior festoneado, como un cortinaje.", opt_valance),
    ("6-frames", "Marcos", "Tres marcos apilados con aire entre ellos.", opt_frames),
    ("7-fleurons", "Fleuretes", "Triptych con un fleurón en cada punta.", opt_fleurons),
]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = []
    for slug, name, desc, fn in OPTIONS:
        for ground_name in ("ink", "cream"):
            img = fn(ground_name)
            path = OUT / f"{slug}-{ground_name}.png"
            img.save(path, "PNG")
        manifest.append((slug, name, desc))
        print(f"{slug:14} {name:12} {desc}")

    # Contact sheet: 7 rows x 2 columns, labelled by folder name in the HTML.
    cell = 220
    sheet = Image.new("RGB", (cell * 2 + 90, cell * len(OPTIONS) + 20), (24, 22, 34))
    from PIL import ImageDraw as _D
    sd = _D.Draw(sheet)
    for i, (slug, name, _desc) in enumerate(manifest):
        for j, ground_name in enumerate(("ink", "cream")):
            img = Image.open(OUT / f"{slug}-{ground_name}.png").resize((cell, cell), Image.LANCZOS)
            sheet.paste(img, (10 + j * (cell + 8), 10 + i * cell))
        sd.text((10 + 2 * cell + 20, 10 + i * cell + cell // 2 - 6),
                slug, fill=(230, 226, 216))
    sheet.save(OUT / "contact-sheet.png", "PNG")
    print(f"\nwrote {len(OPTIONS) * 2} icons + contact-sheet.png to {OUT}")


if __name__ == "__main__":
    main()
