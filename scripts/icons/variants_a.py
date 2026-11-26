#!/usr/bin/env python3
"""Ruway icon set A: three candidates built on the family diamond.

Family rule (Samay/Hakuy): a square rotated 45°, nested fields, flat, no fuss.
Ruway's mark is black → red → black, with theatre ornament used at most once.

Each candidate bends the nesting with a single structural device:

  a1  foco         a circular black core inside the red diamond band: the
                   stage mark answered against the rotated square
  a2  galeria      a horizontal red band crossing the diamond, black above and
                   below it, with the black core sitting inside the band
  a3  marco girado the red field is an upright square inside the diamond

Every option is rendered at 4× and downsampled, so edges stay crisp. Each is
produced on both the stage-black and the parchment ground.
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

from make_candidates import (  # noqa: E402
    BLACK,
    C,
    CX,
    CY,
    RED,
    diamond,
    edge,
    finish,
    ground,
    poly,
)

OUT = _HERE.parent.parent / "assets" / "icons" / "candidates"

R_OUT = 0.44 * C
EDGE_W = 16          # final-scale px: a hairline at 1024 that survives 60 px


# ── Options ──────────────────────────────────────────────────────────────────
def opt_foco(which: str) -> Image.Image:
    """The stage mark: a circular black core in the red band, so the one
    ornament — the spotlight — is only a change of shape, not a drawn figure."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"

    outer = diamond(CX, CY, R_OUT)
    poly(d, outer, fill=BLACK)
    poly(d, diamond(CX, CY, 0.300 * C), fill=RED)

    r = 0.150 * C
    d.ellipse([CX - r, CY - r, CX + r, CY + r], fill=BLACK)
    edge(d, outer, lit, width=EDGE_W)
    return finish(img)


def opt_galeria(which: str) -> Image.Image:
    """A single red rail crossing the diamond wall to wall, black above and
    below it, the black core resting on the rail."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"

    outer = diamond(CX, CY, R_OUT)
    poly(d, outer, fill=BLACK)

    rail = 0.128 * C
    inset = R_OUT - rail
    poly(d, [
        (CX - inset, CY - rail),
        (CX + inset, CY - rail),
        (CX + R_OUT, CY),
        (CX + inset, CY + rail),
        (CX - inset, CY + rail),
        (CX - R_OUT, CY),
    ], fill=RED)

    poly(d, diamond(CX, CY, 0.128 * C), fill=BLACK)
    edge(d, outer, lit, width=EDGE_W)
    return finish(img)


def opt_marco(which: str) -> Image.Image:
    """The red field is an upright square set inside the diamond, answering the
    rotated square with its own opposite; the black core sits inside it."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"

    outer = diamond(CX, CY, R_OUT)
    poly(d, outer, fill=BLACK)

    half = 0.205 * C
    d.rectangle([CX - half, CY - half, CX + half, CY + half], fill=RED)

    poly(d, diamond(CX, CY, 0.132 * C), fill=BLACK)
    edge(d, outer, lit, width=EDGE_W)
    return finish(img)


OPTIONS = [
    ("a1", "Foco", "Núcleo redondo negro dentro del rombo rojo.", opt_foco),
    ("a2", "Galería", "Banda roja horizontal entre campos negros.", opt_galeria),
    ("a3", "Marco girado", "Cuadrado recto rojo entre dos rombos negros.", opt_marco),
]


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    for slug, name, desc, fn in OPTIONS:
        for ground_name in ("ink", "cream"):
            path = OUT / f"{slug}-{ground_name}.png"
            fn(ground_name).save(path, "PNG")
        print(f"{slug:4} {name:14} {desc}")
    print(f"\nwrote {len(OPTIONS) * 2} icons to {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
