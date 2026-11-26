#!/usr/bin/env python3
"""Ruway icon candidates — batch B.

Batch A holds seven concentric triptychs, so batch B changes the composition
instead of the ornament. Every option keeps the brief: a square on point, flat
fields reading black → red → black, no gradient, no gloss, and — on the ink
ground only — a gilt rim that keeps the black outer field visible.

  b1  cortina   a vertical red band between two black fields, the black core
                inside: two curtain halves parted. Black still holds both poles
  b2  planta    the red field is an axis-aligned square inside the diamond — a
                stage plan seen from above, the only straight-edged note
  b3  foco      the black core is a circle: a spotlight on an empty stage, the
                only round note in an otherwise all-diagonal family

Rendered at 4× and downsampled, exactly like make_candidates.py.

The rim is a filled gilt diamond with an inset black diamond drawn on top,
then the fields are laid inside it. That keeps the stroke on the mark (never
outside it) and avoids mitre spikes at the acute vertices. 0.047 C measured
along the diagonal is 0.033 C perpendicular: above the 3%-of-width floor.
"""

from __future__ import annotations

from PIL import ImageDraw

from make_candidates import (
    BLACK,
    C,
    CX,
    CY,
    GILT,
    OUT,
    RED,
    diamond,
    finish,
    ground,
    poly,
)

R_OUT = 0.455 * C
R_IN = 0.408 * C


def stage(which: str):
    """Ground plus a laid gilt rim; returns the drawing surface and the radius
    every field must stay inside."""
    img = ground(which)
    d = ImageDraw.Draw(img)
    if which == "ink":
        poly(d, diamond(CX, CY, R_OUT), fill=GILT)
        poly(d, diamond(CX, CY, R_IN), fill=BLACK)
        return img, d, R_IN
    poly(d, diamond(CX, CY, R_OUT), fill=BLACK)
    return img, d, R_OUT


def opt_cortina(which: str):
    img, d, r = stage(which)
    rb = r - 0.070 * C
    w = 0.165 * C
    poly(
        d,
        [
            (CX, CY - rb),
            (CX + w, CY - rb + w),
            (CX + w, CY + rb - w),
            (CX, CY + rb),
            (CX - w, CY + rb - w),
            (CX - w, CY - rb + w),
        ],
        fill=RED,
    )
    poly(d, diamond(CX, CY, 0.120 * C), fill=BLACK)
    return finish(img)


def opt_planta(which: str):
    """A straight red square inside the diamond. Half-side 0.175 C leaves
    0.034 C of black on the diagonal at the tightest point, so the red never
    touches the rim."""
    img, d, r = stage(which)
    h = 0.175 * C
    d.rectangle([CX - h, CY - h, CX + h, CY + h], fill=RED)
    poly(d, diamond(CX, CY, 0.088 * C), fill=BLACK)
    return finish(img)


def opt_foco(which: str):
    img, d, r = stage(which)
    poly(d, diamond(CX, CY, 0.315 * C), fill=RED)
    rad = 0.155 * C
    d.ellipse([CX - rad, CY - rad, CX + rad, CY + rad], fill=BLACK)
    return finish(img)


OPTIONS = [
    ("b1", "Cortina", "Diamante partido por una banda roja vertical.", opt_cortina),
    ("b2", "Planta", "Cuadrado rojo recto dentro del rombo negro.", opt_planta),
    ("b3", "Foco", "Núcleo negro redondo sobre un campo rojo.", opt_foco),
]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for slug, name, desc, fn in OPTIONS:
        for ground_name in ("ink", "cream"):
            fn(ground_name).save(OUT / f"{slug}-{ground_name}.png", "PNG")
        print(f"{slug:4} {name:10} {desc}")
    print(f"\nwrote {len(OPTIONS) * 2} icons to {OUT}")


if __name__ == "__main__":
    main()
