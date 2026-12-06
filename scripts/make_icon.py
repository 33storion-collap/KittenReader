#!/usr/bin/env python3
"""Generate native macOS AppIcon.icns with KittenReader's minimal Kitten logo.

Matches the app's exact theme palettes (Smoky Fire default, Pine & Ember, Obsidian Plum).
Uses 4x supersampled Bezier geometry so edges stay razor-sharp from 16px to 1024px.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import tempfile
from PIL import Image, ImageDraw

THEMES = {
    ("smokyFire", "dark"): {
        "bg_top": (34, 25, 18),
        "bg_bot": (20, 15, 10),
        "rim": (90, 57, 24, 255),
        "cat": (255, 148, 8, 255),
        "face": (24, 18, 13, 255),
    },
    ("smokyFire", "light"): {
        "bg_top": (255, 255, 255),
        "bg_bot": (239, 242, 244),
        "rim": (222, 198, 190, 255),
        "cat": (168, 50, 15, 255),
        "face": (248, 249, 250, 255),
    },
    ("pineEmber", "dark"): {
        "bg_top": (34, 70, 70),
        "bg_bot": (20, 43, 43),
        "rim": (84, 104, 86, 255),
        "cat": (249, 201, 130, 255),
        "face": (25, 52, 52, 255),
    },
    ("pineEmber", "light"): {
        "bg_top": (255, 252, 247),
        "bg_bot": (240, 232, 218),
        "rim": (196, 201, 193, 255),
        "cat": (32, 66, 66, 255),
        "face": (248, 243, 234, 255),
    },
    ("obsidianPlum", "dark"): {
        "bg_top": (66, 38, 55),
        "bg_bot": (38, 22, 32),
        "rim": (110, 68, 76, 255),
        "cat": (244, 163, 132, 255),
        "face": (48, 28, 40, 255),
    },
    ("obsidianPlum", "light"): {
        "bg_top": (255, 250, 247),
        "bg_bot": (242, 229, 220),
        "rim": (212, 194, 196, 255),
        "cat": (74, 44, 63, 255),
        "face": (250, 239, 233, 255),
    },
}


def _quad(p0, p1, p2, steps: int = 24):
    pts = []
    for i in range(1, steps + 1):
        t = i / steps
        u = 1.0 - t
        x = u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0]
        y = u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def _cubic(p0, p1, p2, p3, steps: int = 32):
    pts = []
    for i in range(1, steps + 1):
        t = i / steps
        u = 1.0 - t
        x = u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def _scale_pts(pts, origin: float, scale: float):
    return [(origin + x * scale, origin + y * scale) for x, y in pts]


def _cat_head_polygon():
    # Exact match to assets/kitten-logo.svg (viewBox 0..24)
    pts = [(4.0, 13.4), (4.7, 5.1)]
    pts += _quad((4.7, 5.1), (4.9, 3.8), (6.2, 4.4))
    pts.append((9.3, 6.7))
    pts += _quad((9.3, 6.7), (12.0, 6.1), (14.7, 6.7))
    pts.append((17.8, 4.4))
    pts += _quad((17.8, 4.4), (19.1, 3.8), (19.3, 5.1))
    pts.append((20.0, 13.4))
    pts += _cubic((20.0, 13.4), (20.0, 17.8), (16.7, 20.3), (12.0, 20.3))
    pts += _cubic((12.0, 20.3), (7.3, 20.3), (4.0, 17.8), (4.0, 13.4))
    return pts


def _cat_nose_polygon():
    pts = [(10.95, 14.45)]
    pts += _quad((10.95, 14.45), (12.0, 14.05), (13.05, 14.45), 14)
    pts += _quad((13.05, 14.45), (12.45, 15.60), (12.0, 15.70), 14)
    pts += _quad((12.0, 15.70), (11.55, 15.60), (10.95, 14.45), 14)
    return pts


def _cat_mouth_polyline():
    pts = [(10.45, 16.65)]
    pts += _quad((10.45, 16.65), (11.2, 17.45), (12.0, 16.55), 14)
    pts += _quad((12.0, 16.55), (12.8, 17.45), (13.55, 16.65), 14)
    return pts


def draw_icon(size: int, theme: str = "smokyFire", mode: str = "dark") -> Image.Image:
    pal = THEMES.get((theme, mode), THEMES[("smokyFire", "dark")])
    ss = 4 if size <= 256 else 2
    s = size * ss

    # Vertical gradient clipped cleanly inside macOS squircle mask
    grad = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(grad)
    margin = int(round(s * (88 / 1024)))
    radius = int(round(s * (196 / 1024)))
    y0, y1 = margin, s - margin
    span = max(1, y1 - y0)
    r0, g0, b0 = pal["bg_top"]
    r1, g1, b1 = pal["bg_bot"]
    for y in range(y0, y1 + 1):
        f = (y - y0) / span
        col = (int(r0 + (r1 - r0) * f), int(g0 + (g1 - g0) * f), int(b0 + (b1 - b0) * f), 255)
        gdraw.line([(margin, y), (s - margin, y)], fill=col)

    # Draw subtle inner rim INSIDE the clipped gradient so edges stay crisp on any macOS wallpaper
    rim_w = max(2, int(round(s * (12 / 1024))))
    rim_in = margin + rim_w // 2
    gdraw.rounded_rectangle(
        [rim_in, rim_in, s - rim_in, s - rim_in],
        radius=max(1, radius - rim_w // 2),
        outline=pal["rim"],
        width=rim_w,
    )

    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([margin, margin, s - margin, s - margin], radius=radius, fill=255)

    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    img.paste(grad, (0, 0), mask)
    draw = ImageDraw.Draw(img, "RGBA")

    # Cat silhouette centered in the squircle (matches SVG transform translate(116, 116) scale(33) on 1024)
    origin = s * (116 / 1024)
    scale = s * (33 / 1024)

    draw.polygon(_scale_pts(_cat_head_polygon(), origin, scale), fill=pal["cat"])

    # Eyes
    for cx, cy in ((9.1, 12.5), (14.9, 12.5)):
        rx, ry = 1.15 * scale, 1.30 * scale
        ex, ey = origin + cx * scale, origin + cy * scale
        draw.ellipse([ex - rx, ey - ry, ex + rx, ey + ry], fill=pal["face"])

    # Nose
    draw.polygon(_scale_pts(_cat_nose_polygon(), origin, scale), fill=pal["face"])

    # Gentle cat mouth (skip at tiny 16px so silhouette stays crisp)
    if size >= 32:
        mpts = _scale_pts(_cat_mouth_polyline(), origin, scale)
        mw = max(2, int(round(0.90 * scale)))
        draw.line(mpts, fill=pal["face"], width=mw, joint="curve")
        r_cap = mw / 2.0
        for px, py in (mpts[0], mpts[-1]):
            draw.ellipse([px - r_cap, py - r_cap, px + r_cap, py + r_cap], fill=pal["face"])

    return img.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser(description="Generate KittenReader AppIcon.icns or PNG preview.")
    ap.add_argument("output", help="Output .icns or .png path")
    ap.add_argument("--theme", default="smokyFire", choices=["smokyFire", "pineEmber", "obsidianPlum"])
    ap.add_argument("--mode", default="dark", choices=["dark", "light"])
    ap.add_argument("--size", type=int, default=512, help="PNG size if output ends with .png")
    args = ap.parse_args()

    if args.output.lower().endswith(".png"):
        draw_icon(args.size, args.theme, args.mode).save(args.output)
        return

    tmp = tempfile.mkdtemp(prefix="kitten_icon_")
    try:
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.makedirs(iconset)
        for px in (16, 32, 128, 256, 512):
            draw_icon(px, args.theme, args.mode).save(os.path.join(iconset, f"icon_{px}x{px}.png"))
            draw_icon(px * 2, args.theme, args.mode).save(os.path.join(iconset, f"icon_{px}x{px}@2x.png"))
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", args.output], check=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
