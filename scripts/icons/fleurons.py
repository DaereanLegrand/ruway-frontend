#!/usr/bin/env python3
"""Ruway icon — the fleuron mark.

A 45-degree diamond. A white/black CHECKERBOARD is the single base layer and
shows through both the outer band and the centre. Layered on top of it: the red
diamond with one gold outline, and a fleuron rooted on that outline at each
vertex, radiating outward (no rotation).

The light ground inverts the checker, so the same pattern still contrasts with
the page. There is no border around the outer edge.

Every ornament is verified per pixel against the silhouette: `assert_inside`
fails the build if a single gilt pixel would escape the mark.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from make_candidates import (  # noqa: E402
    BLACK,
    C,
    CX,
    CY,
    GILT,
    GREY,
    RED,
    SS,
    diamond,
    finish,
    ground,
    poly,
)

OUT = Path(__file__).resolve().parent.parent.parent / "assets" / "icons" / "candidates"

# Nested half-diagonals. The black band (R_OUT - R_RED = 0.150 C) holds the
# fleurons.
R_OUT = 0.446 * C       # outer edge of the grey field
R_RED = 0.290 * C       # the red diamond; its edge IS the one gold outline
R_CORE = 0.150 * C      # black core
OUTLINE = int(0.020 * C)  # the single gold outline's thickness
# Vertex directions: top, right, bottom, left.
VERTICES = (
    (CX, CY - R_OUT, -math.pi / 2),
    (CX + R_OUT, CY, 0.0),
    (CX, CY + R_OUT, math.pi / 2),
    (CX - R_OUT, CY, math.pi),
)


def required_inset(reach: float, spread: float, bead: float,
                   margin: float) -> float:
    """How far inside the silhouette a fleuron must be anchored to fit.

    The diamond's metric is L1 and every vertex lies on an axis, so a stroke at
    +/-spread from the axis contributes reach*(cos spread + sin spread) to its
    distance from the centre. The centre stroke only contributes reach. Fitting
    therefore needs:

        (R_OUT - inset) + reach*(cos spread + sin spread) + bead <= R_OUT
        inset >= reach*(cos spread + sin spread) + bead + margin
    """
    return reach * (math.cos(spread) + math.sin(spread)) + bead + margin


def _fleuron_anchors(outset: float):
    """Anchor points on the red diamond's outline, one per vertex.

    `outset` shifts the anchor slightly along the vertex axis; 0 means the
    fleuron starts exactly on the gold outline, which is what makes it read as
    attached to the line rather than floating near it.
    """
    out = []
    for ang in (-math.pi / 2, 0.0, math.pi / 2, math.pi):
        # Start at the OUTER edge of the gold band, so the stem touches the
        # outline instead of being buried under it.
        d = R_RED + OUTLINE + outset
        out.append((CX + math.cos(ang) * d, CY + math.sin(ang) * d, ang))
    return out


def fleuron(d: ImageDraw.ImageDraw, x: float, y: float, ang: float, *,
            reach: float, stroke: int, bead: float, spread: float,
            dot: float) -> None:
    """Three strokes fanning outward from a point on the outline.

    Drawn on an "L" mask, so the fill is a 0-255 level.
    """
    ink = 255
    for k in (-1, 0, 1):
        a = ang + k * spread
        x2 = x + math.cos(a) * reach
        y2 = y + math.sin(a) * reach
        d.line([(x, y), (x2, y2)], fill=ink, width=stroke)
        d.ellipse([x2 - bead, y2 - bead, x2 + bead, y2 + bead], fill=ink)
    d.ellipse([x - dot, y - dot, x + dot, y + dot], fill=ink)


def _fleuron_layer(*, reach: float, stroke: int, bead: float, spread: float,
                   dot: float, outset: float) -> Image.Image:
    layer = Image.new("L", (C, C), 0)
    d = ImageDraw.Draw(layer)
    for x, y, ang in _fleuron_anchors(outset):
        fleuron(d, x, y, ang, reach=reach, stroke=stroke, bead=bead,
                spread=spread, dot=dot)
    return layer


def chessboard(tile: int, *, invert: bool = False) -> Image.Image:
    """A pure white/black checker with AXIS-ALIGNED squares.

    The squares stay level with the page: only the mark is rotated 45 degrees.
    A rotated grid would make the pattern fight the diamond, and at launcher
    size it collapses into noise.

    `invert` swaps the two colours, which is how the light ground stays legible:
    the same pattern reads correctly on parchment only when the squares are
    exchanged. No tint: the pattern is exactly black and white.
    """
    if invert:
        dark, light = (0xFF, 0xFF, 0xFF), (0x00, 0x00, 0x00)
    else:
        dark, light = (0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF)

    board = Image.new("RGB", (C, C), dark)
    d = ImageDraw.Draw(board)
    n = int(math.ceil(C / tile)) + 2
    for iy in range(-n, n + 1):
        for ix in range(-n, n + 1):
            if (ix + iy) % 2 != 0:
                continue
            x0 = CX + ix * tile - tile / 2
            y0 = CY + iy * tile - tile / 2
            d.rectangle([x0, y0, x0 + tile - 1, y0 + tile - 1], fill=light)
    return board


def vignette(size: tuple[int, int], strength: float,
             inner: float = 0.30, extent: float | None = None) -> Image.Image:
    """A radial darkening layer, transparent at the centre.

    Returned as an "L" mask: 0 where nothing changes, `strength` × 255 at the
    rim. `inner` is the fraction of the radius that stays untouched.

    `extent` is the radius (in pixels) at which the falloff reaches full
    strength. It MUST be the mark's reach, not the canvas half-diagonal: the
    icon only occupies ~45% of the canvas, so normalising to the canvas left the
    vignette almost entirely off the artwork.
    """
    import numpy as np

    w, h = size
    reach = extent if extent is not None else min(w, h) / 2
    ys, xs = np.mgrid[0:h, 0:w]
    dist = np.sqrt((xs - w / 2.0) ** 2 + (ys - h / 2.0) ** 2)
    r = dist / reach
    ramp = np.clip((r - inner) / max(1e-6, 1.0 - inner), 0.0, 1.0)
    # Smooth the ramp so the edge does not band.
    ramp = ramp * ramp * (3 - 2 * ramp)
    return Image.fromarray((ramp * 255 * strength).astype("uint8"), "L")


def _mark_mask(radius: float) -> Image.Image:
    m = Image.new("L", (C, C), 0)
    ImageDraw.Draw(m).polygon(diamond(CX, CY, radius), fill=255)
    return m


def _erode(mask: Image.Image, px: int) -> Image.Image:
    out = mask
    for k in range(1, 5):
        step = max(1, px * k // 4)
        for dx, dy in ((step, 0), (-step, 0), (0, step), (0, -step)):
            out = ImageChops.multiply(out, ImageChops.offset(mask, dx, dy))
    return out


def assert_inside(layer: Image.Image, slug: str, margin: float = 0.012) -> None:
    """Fail unless every gilt pixel is inside the silhouette, minus a margin."""
    safe = _erode(_mark_mask(R_OUT - OUTLINE / 2), int(margin * C))
    outside = ImageChops.subtract(layer, safe)
    if outside.getbbox() is not None:
        raise SystemExit(
            f"{slug}: gilt pixels leave the mark (bbox {outside.getbbox()})"
        )


def build(which: str, *, slug: str, reach: float, stroke: int, bead: float,
          spread: float, dot: float, outset: float, tile: float = 0.070,
          extra_width: int = 0,
          vignette_mode: str = "all",
          vignette_strength: float = 0.55,
          vignette_inner: float = 0.30) -> Image.Image:
    img = ground(which)
    d = ImageDraw.Draw(img)
    lit = which == "ink"

    # 1. The checkerboard, already vignetted if the mode asks for it. Doing the
    #    falloff HERE, before anything is layered on, is what makes the
    #    "checker only" mode exact: the red field and the ornament are drawn
    #    afterwards and therefore never darkened.
    board = chessboard(max(8, int(tile * C)), invert=(which != "ink"))
    if vignette_mode in ("all", "checker"):
        board = _shade(
            board,
            vignette((C, C), vignette_strength, vignette_inner,
                     extent=R_OUT),
        )
    img.paste(board, (0, 0), _mark_mask(R_OUT))

    # 2. The single gold outline: a filled diamond drawn UNDER the red, because
    #    stroking the red's edge puts half the stroke beneath the fill where it
    #    vanishes.
    poly(d, diamond(CX, CY, R_RED + OUTLINE), fill=GILT)

    # 3. The red diamond, filling up to its edge inside that gold band.
    poly(d, diamond(CX, CY, R_RED), fill=RED)

    # 4. The core is punched back through to the board, because the checker
    #    replaced both the outer field and the black core.
    core_mask = Image.new("L", (C, C), 0)
    ImageDraw.Draw(core_mask).polygon(diamond(CX, CY, R_CORE), fill=255)
    img.paste(board, (0, 0), core_mask)

    # 5. Fleurons, anchored on the gold outline and growing into the checker.
    layer = _fleuron_layer(reach=reach, stroke=stroke + extra_width * SS,
                           bead=bead, spread=spread, dot=dot, outset=outset)
    assert_inside(layer, slug)
    img.paste(Image.new("RGB", (C, C), GILT), (0, 0), layer)

    # 6. "all": the falloff covers the entire ICON — the red field and the
    #    ornament too. It is clipped to the mark, or it would dirty the page
    #    around the icon as well.
    if vignette_mode == "all":
        falloff = ImageChops.multiply(
            vignette((C, C), vignette_strength, vignette_inner,
                     extent=R_OUT),
            _mark_mask(R_OUT),
        )
        img = _shade(img, falloff)

    return finish(img)


def _shade(img: Image.Image, mask: Image.Image) -> Image.Image:
    """Darken `img` where `mask` is non-zero (mask = amount of black)."""
    black = Image.new("RGB", img.size, (0, 0, 0))
    return Image.composite(black, img, mask)


# ── The final mark ───────────────────────────────────────────────────────────
# One icon, no variants. K6: heavier fleuron strokes, checkered base, lifted
# by a strong white wash so the pattern reads as charcoal-on-white rather than
# harsh black-on-white.
FINAL = dict(
    slug="ruway",
    name="Ruway",
    desc="Pure black/white checker base, red field, one gold outline, "
         "heavy fleuron rooted on the outline, vignette over the whole icon.",
    reach=0.054 * C,
    stroke=int(6 * SS),
    bead=0.010 * C,
    spread=0.46,
    dot=0.008 * C,
    outset=0.0,
    tile=0.072,
    vignette_mode="all",
    vignette_strength=0.55,
    vignette_inner=0.30,
)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    data = dict(FINAL)
    slug = data.pop("slug")
    name = data.pop("name")
    desc = data.pop("desc")
    for which in ("ink", "cream"):
        build(which, slug=slug, **data).save(
            OUT / f"{slug}-{which}.png", "PNG")
    print(f"{slug} — {name}: {desc}")


if __name__ == "__main__":
    main()
