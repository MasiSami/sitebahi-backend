"""Store artwork, generated rather than hand-exported.

Run it from the repo root:

    python scripts/gen_art.py

What it makes, and why each one has to exist:

* ``ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png`` — every size Xcode
  asks for, full-bleed and with **no alpha channel**. Apple rejects an app icon
  that has one (ITMS-90717), and it applies its own squircle mask, so an icon
  that carries its own rounded corners ends up with the mask cutting *inside*
  the rounding and a rim of dead pixels showing. ``assets/brand/icon-1024.png``
  is drawn with rounded corners for the Windows/Android faces, so the corners
  are filled back in here before anything is resized.

* ``store/play/icon-512.png`` — the Play listing icon. 512x512, 32-bit.
* ``store/play/feature-graphic.png`` — 1024x500, required for a Play listing.
* ``store/appstore/marketing-1024.png`` — the same square Apple shows on the
  product page, kept alongside the listing text.

Nothing here is imported by the app; the running app draws its brand from
``lib/core/brand.dart``. This only feeds the stores.
"""

from __future__ import annotations

import os
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAND = os.path.join(ROOT, "assets", "brand")
FONTS = os.path.join(ROOT, "assets", "fonts")
IOS_SET = os.path.join(ROOT, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
STORE = os.path.join(ROOT, "store")

# The brand, matching lib/core/theme.dart.
ORANGE = (249, 115, 22)
ORANGE_DARK = (194, 65, 12)
INK = (15, 23, 42)
WHITE = (255, 255, 255)


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(os.path.join(FONTS, name), size)


def flood_corners(src: Image.Image) -> Image.Image:
    """Returns [src] with every see-through pixel replaced by the plate colour.

    The plate is a diagonal gradient, so the corners cannot be filled with one
    flat colour without a visible seam. Each transparent pixel instead takes the
    colour of the first fully opaque pixel on the straight line from it to the
    centre of the image — which, for a rounded-corner plate, is the gradient
    value it would have had anyway. Cheap, exact, and no dependency on numpy.
    """
    src = src.convert("RGBA")
    w, h = src.size
    px = src.load()
    out = Image.new("RGB", (w, h))
    op = out.load()
    cx, cy = (w - 1) / 2.0, (h - 1) / 2.0

    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a >= 250:
                op[x, y] = (r, g, b)
                continue
            # Walk toward the centre until the plate is properly opaque.
            dx, dy = cx - x, cy - y
            steps = int(max(abs(dx), abs(dy)))
            found = (ORANGE[0], ORANGE[1], ORANGE[2])
            for i in range(1, steps + 1):
                sx = int(round(x + dx * i / steps))
                sy = int(round(y + dy * i / steps))
                pr, pg, pb, pa = px[sx, sy]
                if pa >= 250:
                    found = (pr, pg, pb)
                    break
            op[x, y] = found
    return out


# Every slot Xcode's AppIcon set declares, as (filename, pixel size).
IOS_ICONS = [
    ("Icon-App-20x20@1x.png", 20),
    ("Icon-App-20x20@2x.png", 40),
    ("Icon-App-20x20@3x.png", 60),
    ("Icon-App-29x29@1x.png", 29),
    ("Icon-App-29x29@2x.png", 58),
    ("Icon-App-29x29@3x.png", 87),
    ("Icon-App-40x40@1x.png", 40),
    ("Icon-App-40x40@2x.png", 80),
    ("Icon-App-40x40@3x.png", 120),
    ("Icon-App-60x60@2x.png", 120),
    ("Icon-App-60x60@3x.png", 180),
    ("Icon-App-76x76@1x.png", 76),
    ("Icon-App-76x76@2x.png", 152),
    ("Icon-App-83.5x83.5@2x.png", 167),
    ("Icon-App-1024x1024@1x.png", 1024),
]


def ios_icons(plate: Image.Image) -> None:
    for name, size in IOS_ICONS:
        img = plate if size == 1024 else plate.resize((size, size), Image.LANCZOS)
        # `optimize` only; no alpha, no colour profile, nothing for the
        # App Store's asset validator to object to.
        img.convert("RGB").save(os.path.join(IOS_SET, name), "PNG", optimize=True)
    print(f"ios: {len(IOS_ICONS)} icons written to {IOS_SET}")


def gradient(size: tuple[int, int], a: tuple[int, int, int], b: tuple[int, int, int]) -> Image.Image:
    """A diagonal two-stop gradient, the one the brand plate uses."""
    w, h = size
    img = Image.new("RGB", size)
    d = ImageDraw.Draw(img)
    span = w + h
    for i in range(span):
        t = i / (span - 1)
        d.line(
            [(i, 0), (0, i)],
            fill=(
                round(a[0] + (b[0] - a[0]) * t),
                round(a[1] + (b[1] - a[1]) * t),
                round(a[2] + (b[2] - a[2]) * t),
            ),
        )
    return img


def rounded(plate: Image.Image, radius_factor: float = 0.24) -> Image.Image:
    """The plate with its corners back, as RGBA — for use on a coloured field."""
    w, h = plate.size
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, w - 1, h - 1], radius=int(w * radius_factor), fill=255
    )
    out = plate.convert("RGBA")
    out.putalpha(mask)
    return out


def feature_graphic(plate: Image.Image) -> Image.Image:
    """Play's 1024x500 banner.

    Play crops this to different shapes on different surfaces and sometimes lays
    a play button over the middle, so everything that matters lives in the left
    two-thirds and well inside the edges.
    """
    W, H = 1024, 500
    img = gradient((W, H), (250, 140, 60), ORANGE_DARK)
    d = ImageDraw.Draw(img)

    # A couple of very faint circles, so a flat orange rectangle does not read
    # as a rendering failure.
    veil = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    vd = ImageDraw.Draw(veil)
    vd.ellipse([W - 210, -180, W + 200, 230], fill=(255, 255, 255, 18))
    vd.ellipse([W - 330, 250, W + 90, 670], fill=(255, 255, 255, 12))
    img = Image.alpha_composite(img.convert("RGBA"), veil).convert("RGB")
    d = ImageDraw.Draw(img)

    icon = rounded(plate).resize((150, 150), Image.LANCZOS)
    # A white frame, because the plate is the same orange as the field behind it
    # and without one it reads as a faint rectangle rather than as the app icon.
    d.rounded_rectangle([64, 88, 230, 254], radius=48, fill=WHITE)
    img.paste(icon, (72, 96), icon)

    d.text((262, 104), "SITEBAHI", font=font("Poppins-Bold.ttf", 74), fill=WHITE)
    d.text(
        (266, 196),
        "Know every site. Control every rupee.",
        font=font("Poppins-Medium.ttf", 29),
        fill=(255, 234, 214),
    )
    d.text(
        (72, 316),
        "Daily site ledger · Labour & wages · Materials\nBills & payments · 120+ site calculators · Works offline",
        font=font("Poppins-SemiBold.ttf", 30),
        fill=WHITE,
        spacing=14,
    )
    return img


def main() -> int:
    src_path = os.path.join(BRAND, "icon-1024.png")
    if not os.path.exists(src_path):
        print(f"missing {src_path}", file=sys.stderr)
        return 1

    plate = flood_corners(Image.open(src_path))
    plate.save(os.path.join(BRAND, "icon-1024-fullbleed.png"), "PNG", optimize=True)

    ios_icons(plate)

    play = os.path.join(STORE, "play")
    appstore = os.path.join(STORE, "appstore")
    os.makedirs(play, exist_ok=True)
    os.makedirs(appstore, exist_ok=True)

    # Play wants a 32-bit PNG and rounds the corners itself, so this is the
    # full-bleed square with an opaque alpha channel bolted on.
    icon512 = plate.resize((512, 512), Image.LANCZOS).convert("RGBA")
    icon512.save(os.path.join(play, "icon-512.png"), "PNG", optimize=True)

    feature_graphic(plate).save(
        os.path.join(play, "feature-graphic.png"), "PNG", optimize=True
    )
    plate.save(os.path.join(appstore, "marketing-1024.png"), "PNG", optimize=True)

    print(f"play:     {play}")
    print(f"appstore: {appstore}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
