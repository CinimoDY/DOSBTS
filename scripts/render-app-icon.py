"""
Render the DOSBTS app icon — the eiDotter yolk as a CGM sensor, on CGA black.

The eiDotter yolk mark (v0.55.0, 48-unit box) plus a small filament hole in the
upper right of the dome, off centre so the yolk doesn't read as an eye. The
mark's outline is a polygon whose straight segments show at 1024 px, so
BODY_PATH is a smooth (Catmull-Rom) curve through the same points.

Uses Pillow primitives only (no libcairo / numpy). Everything is drawn at
SUPERSAMPLE x resolution and downscaled, which anti-aliases the edges.
scripts/app-icon.svg mirrors the `any` variant; keep the two in sync.

Variants (iOS 18+ single-size app icon appearances):
  any     full colour on the black CGA background
  dark    same art on a transparent background (iOS supplies the backdrop)
  tinted  grayscale luminance on transparent — iOS applies the tint colour

Usage: python3 scripts/render-app-icon.py [--out DIR]
"""

import argparse
import os
import re

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SUPERSAMPLE = 4

# --- Palettes: body, dome and shine are the eiDotter yolk's own colours ---
BLACK = (0, 0, 0)
COLOUR = {
    "body": (255, 176, 0),                                                 # #FFB000
    "dome": ((255, 220, 122), (255, 180, 0), (222, 138, 0)),               # #FFDC7A #FFB400 #DE8A00
    "shine": (255, 226, 160),                                              # #FFE2A0
    "hole_ring": (154, 87, 0),                                             # #9A5700
}
GREYSCALE = {
    "body": (180,) * 3,
    "dome": ((244,) * 3, (220,) * 3, (140,) * 3),
    "shine": (255,) * 3,
    "hole_ring": (90,) * 3,
}

# --- Geometry, in yolk units (the mark's 48-unit box, centred at 24, 24) ---
SCALE = 20.5                       # px per unit; the body spans ~68% of the frame
CENTRE = 24.0
BODY_PATH = (
    "M40.59 24.00 "
    "C40.62 24.48 40.63 24.97 40.60 25.45 "
    "C40.57 25.93 40.50 26.41 40.41 26.89 "
    "C40.31 27.37 40.19 27.84 40.03 28.30 "
    "C39.87 28.76 39.68 29.20 39.47 29.63 "
    "C39.26 30.06 39.01 30.48 38.75 30.88 "
    "C38.49 31.28 38.21 31.67 37.92 32.04 "
    "C37.63 32.41 37.33 32.77 37.02 33.12 "
    "C36.71 33.47 36.39 33.80 36.07 34.13 "
    "C35.75 34.46 35.43 34.79 35.10 35.10 "
    "C34.77 35.41 34.43 35.72 34.09 36.02 "
    "C33.75 36.32 33.40 36.62 33.04 36.90 "
    "C32.68 37.18 32.30 37.47 31.92 37.73 "
    "C31.54 37.99 31.15 38.23 30.74 38.45 "
    "C30.33 38.67 29.90 38.87 29.47 39.03 "
    "C29.04 39.20 28.59 39.34 28.14 39.44 "
    "C27.69 39.54 27.22 39.60 26.76 39.63 "
    "C26.30 39.66 25.82 39.65 25.36 39.60 "
    "C24.90 39.55 24.45 39.47 24.00 39.36 "
    "C23.55 39.25 23.11 39.10 22.69 38.94 "
    "C22.27 38.78 21.86 38.58 21.46 38.39 "
    "C21.06 38.20 20.68 37.99 20.31 37.78 "
    "C19.93 37.57 19.57 37.35 19.21 37.15 "
    "C18.85 36.95 18.50 36.74 18.15 36.55 "
    "C17.79 36.36 17.44 36.17 17.08 35.99 "
    "C16.72 35.81 16.36 35.64 15.98 35.46 "
    "C15.60 35.28 15.21 35.12 14.82 34.94 "
    "C14.43 34.76 14.03 34.57 13.63 34.37 "
    "C13.23 34.17 12.81 33.97 12.41 33.73 "
    "C12.01 33.49 11.60 33.23 11.21 32.95 "
    "C10.82 32.67 10.44 32.36 10.09 32.03 "
    "C9.74 31.70 9.40 31.34 9.10 30.95 "
    "C8.80 30.56 8.51 30.15 8.27 29.72 "
    "C8.03 29.29 7.81 28.85 7.63 28.39 "
    "C7.45 27.93 7.32 27.44 7.20 26.96 "
    "C7.08 26.48 7.00 25.98 6.94 25.49 "
    "C6.88 25.00 6.86 24.50 6.86 24.00 "
    "C6.86 23.50 6.88 23.01 6.93 22.51 "
    "C6.97 22.01 7.04 21.51 7.13 21.02 "
    "C7.22 20.53 7.32 20.04 7.45 19.56 "
    "C7.58 19.08 7.73 18.61 7.90 18.14 "
    "C8.07 17.68 8.27 17.21 8.49 16.77 "
    "C8.71 16.32 8.96 15.88 9.23 15.47 "
    "C9.51 15.06 9.81 14.66 10.14 14.29 "
    "C10.47 13.92 10.82 13.57 11.20 13.26 "
    "C11.58 12.95 11.99 12.66 12.41 12.41 "
    "C12.83 12.16 13.28 11.95 13.73 11.76 "
    "C14.18 11.57 14.64 11.42 15.10 11.29 "
    "C15.56 11.16 16.03 11.08 16.49 11.00 "
    "C16.95 10.92 17.41 10.87 17.86 10.83 "
    "C18.31 10.79 18.74 10.77 19.17 10.74 "
    "C19.60 10.71 20.01 10.69 20.42 10.66 "
    "C20.83 10.63 21.23 10.60 21.63 10.55 "
    "C22.03 10.51 22.41 10.45 22.81 10.39 "
    "C23.20 10.33 23.60 10.25 24.00 10.18 "
    "C24.40 10.11 24.81 10.01 25.23 9.94 "
    "C25.65 9.87 26.08 9.79 26.52 9.73 "
    "C26.96 9.67 27.41 9.62 27.86 9.60 "
    "C28.31 9.58 28.78 9.58 29.24 9.61 "
    "C29.70 9.64 30.17 9.70 30.62 9.80 "
    "C31.07 9.90 31.53 10.04 31.96 10.21 "
    "C32.40 10.38 32.82 10.59 33.23 10.82 "
    "C33.63 11.05 34.02 11.33 34.39 11.62 "
    "C34.76 11.91 35.10 12.24 35.42 12.58 "
    "C35.74 12.92 36.05 13.29 36.33 13.66 "
    "C36.61 14.03 36.88 14.42 37.13 14.81 "
    "C37.38 15.20 37.61 15.61 37.84 16.01 "
    "C38.07 16.42 38.28 16.82 38.49 17.24 "
    "C38.70 17.66 38.89 18.08 39.08 18.51 "
    "C39.27 18.94 39.45 19.38 39.61 19.82 "
    "C39.77 20.26 39.93 20.71 40.06 21.17 "
    "C40.19 21.63 40.31 22.10 40.40 22.57 "
    "C40.49 23.04 40.56 23.52 40.59 24.00Z"
)
DOME_RADIUS = 10.08
DOME_FOCUS = (20.47, 19.97, 1.01)  # x, y, radius of the gradient's bright spot
DOME_MID_STOP = 0.72
SHINE = (20.37, 19.97, 3.23)
HOLE = (28.6, 21.6, 1.75)
HOLE_RING = 0.5
BLOOM_BLUR = 1.6
BLOOM_OPACITY = 0.5

PX = SCALE * SUPERSAMPLE           # canvas px per yolk unit
CANVAS = SIZE * SUPERSAMPLE


def _to_canvas(x, y):
    return CANVAS / 2 + (x - CENTRE) * PX, CANVAS / 2 + (y - CENTRE) * PX


def _body_points(steps=24):
    """Flatten BODY_PATH (one absolute M, then absolute cubic Cs) to a polygon."""
    nums = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", BODY_PATH)]
    pts = list(zip(nums[::2], nums[1::2]))
    start, out = pts[0], []
    for i in range(1, len(pts), 3):
        c1, c2, end = pts[i:i + 3]
        for n in range(steps):
            t = n / steps
            u = 1 - t
            out.append(_to_canvas(*(
                u ** 3 * start[k] + 3 * u * u * t * c1[k] + 3 * u * t * t * c2[k] + t ** 3 * end[k]
                for k in (0, 1))))
        start = end
    return out


def _body_mask():
    mask = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(mask).polygon(_body_points(), fill=255)
    return mask


def _circle_mask(x, y, r):
    cx, cy = _to_canvas(x, y)
    mask = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(mask).ellipse((cx - r * PX, cy - r * PX, cx + r * PX, cy + r * PX), fill=255)
    return mask


def _fill(mask, color):
    layer = Image.new("RGBA", mask.size, color)
    layer.putalpha(mask)
    return layer


def _mix(a, b, k):
    return tuple(round(a[i] * (1 - k) + b[i] * k) for i in range(3))


def _dome(stops):
    """The dome's focal radial gradient, same maths as SVG's fx/fy/fr."""
    inner, mid, outer = stops
    fx, fy, fr = DOME_FOCUS
    dx, dy, dr = CENTRE - fx, CENTRE - fy, DOME_RADIUS - fr
    a = dx * dx + dy * dy - dr * dr
    left, top = (int(v) for v in _to_canvas(CENTRE - DOME_RADIUS, CENTRE - DOME_RADIUS))
    side = int(2 * DOME_RADIUS * PX) + 2
    data = []
    for row in range(side):
        py = (top + row + 0.5 - CANVAS / 2) / PX + CENTRE - fy
        for col in range(side):
            px = (left + col + 0.5 - CANVAS / 2) / PX + CENTRE - fx
            b = px * dx + py * dy + fr * dr
            t = (b - (b * b - a * (px * px + py * py - fr * fr)) ** 0.5) / a
            t = min(max(t, 0.0), 1.0)
            if t < DOME_MID_STOP:
                data.append(_mix(inner, mid, t / DOME_MID_STOP))
            else:
                data.append(_mix(mid, outer, (t - DOME_MID_STOP) / (1 - DOME_MID_STOP)))
    patch = Image.new("RGB", (side, side))
    patch.putdata(data)
    layer = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    layer.paste(patch, (left, top))
    layer.putalpha(_circle_mask(CENTRE, CENTRE, DOME_RADIUS))
    return layer


def render(mode: str = "any") -> Image.Image:
    tinted = mode == "tinted"
    palette = GREYSCALE if tinted else COLOUR
    img = Image.new("RGBA", (CANVAS, CANVAS), BLACK + (255 if mode == "any" else 0,))
    body = _body_mask()

    # Phosphor bloom behind the yolk (colour variants only)
    if not tinted:
        bloom = body.filter(ImageFilter.GaussianBlur(radius=BLOOM_BLUR * PX))
        img.alpha_composite(_fill(bloom.point(lambda v: round(v * BLOOM_OPACITY)), palette["body"]))

    img.alpha_composite(_fill(body, palette["body"]))
    img.alpha_composite(_dome(palette["dome"]))
    img.alpha_composite(_fill(_circle_mask(*SHINE), palette["shine"]))

    hx, hy, hr = HOLE
    img.alpha_composite(_fill(_circle_mask(hx, hy, hr + HOLE_RING), palette["hole_ring"]))
    img.alpha_composite(_fill(_circle_mask(hx, hy, hr), BLACK))

    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    return img.convert("RGB") if mode == "any" else img


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="scripts")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for mode, name in [("any", "AppIcon-1024.png"),
                       ("dark", "AppIcon-1024-dark.png"),
                       ("tinted", "AppIcon-1024-tinted.png")]:
        path = os.path.join(args.out, name)
        render(mode).save(path, "PNG", optimize=True)
        print(f"wrote {path}")
