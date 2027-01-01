#!/usr/bin/env python3
"""Validate a Fruit Stack theme folder.

    python3 Tools/theme/validate_theme.py <theme-folder>

Checks file names, image shapes and sizes, theme.json keys and values, font files, and the
contrast of text colors against their backgrounds. Exits 1 if there are errors. Standard library
only; image sizes come from macOS `sips`.

Keep DEFAULT_COLORS in sync with PaletteSet in Packages/FruitStackArt/Sources/FruitStackArt/Palette.swift.
"""
import json
import os
import re
import subprocess
import sys

FRUIT_DIAMETERS = [6, 8, 11, 13, 16, 20, 24, 28, 33, 40, 48]  # game units, tiers 1..11
FRUIT_NAMES = ["Cherry", "Strawberry", "Grapes", "Dekopon", "Persimmon", "Apple", "Pear",
               "Peach", "Pineapple", "Melon", "Watermelon"]
DEFAULT_CIRCLE_FRACTION = 1 / 1.7
CRATE_ASPECT = 112 / 138.5  # SceneArt.CrateMetrics().outer width / height
IMAGE_EXTS = {"png", "jpg", "jpeg", "pdf", "heic", "tif", "tiff", "svg", "gif", "webp"}
ASSETS = ([f"fruit_{t:02d}" for t in range(1, 12)] + [f"symbol_{t:02d}" for t in range(1, 12)]
          + ["background", "crate_back", "crate_front", "particle_juice", "particle_seed",
             "particle_confetti", "paper", "icon"])
TOP_KEYS = {"name", "author", "description", "version", "fruitCircleFraction", "tintParticles",
            "blend", "fonts", "colors", "fruits", "images"}
DEFAULT_COLORS = {
    "ink": "#3B2230", "background": "#FBF1DC", "card": "#FFF8EA", "onBackground": "#3B2230",
    "wood": "#C98F56", "woodDark": "#96622F", "woodLight": "#DDAA72", "interior": "#F3DFBC",
    "accent": "#1F7A78", "accentLight": "#5FA8A3", "accentText": "#FFF3D6", "danger": "#D62839",
    "leaf": "#3F8F3F", "leafLight": "#7DB955", "leafOlive": "#6E7D2C", "stem": "#6B4A2B",
    "cream": "#FFF3D6", "tag": "#E9B53C", "tagText": "#3B2230", "awningRed": "#D9644A",
    "hill": "#B9C98A", "titleFill": "#FFF3D6", "titleOutline": "#3B2230", "titleShadow": "#1F7A78",
    "line": "#3B22304D", "guide": "#3B223080",
}
# (text, background, where it's used). Text needs 4.5:1 (spec X-3).
CONTRAST_PAIRS = [
    ("ink", "card", "text on menu cards and labels"),
    ("ink", "interior", "text on stat cells and sliders"),
    ("woodDark", "card", "secondary labels on cards (Best, Biggest fruit, stats)"),
    ("accentText", "accent", "text on primary buttons"),
    ("tagText", "tag", "text on the 'next fruit' price tag"),
    ("onBackground", "background", "text drawn straight on the background"),
    ("cream", "danger", "text on red banners"),
]
HEX = re.compile(r"^#?([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$")

errors, warnings = [], []


def err(msg):
    errors.append(msg)


def warn(msg):
    warnings.append(msg)


def rgb(hexstr):
    h = hexstr.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def luminance(c):
    def lin(v):
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(v) for v in c)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(rgb(a)), luminance(rgb(b))
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def image_size(path):
    try:
        out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path],
                             capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    w = re.search(r"pixelWidth:\s*(\d+)", out)
    h = re.search(r"pixelHeight:\s*(\d+)", out)
    return (int(w.group(1)), int(h.group(1))) if w and h else None


def safe_join(folder, name):
    full = os.path.realpath(os.path.join(folder, name))
    return full if full.startswith(os.path.realpath(folder) + os.sep) else None


def main():
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        print(__doc__)
        return 2
    folder = sys.argv[1]

    # --- theme.json ---
    manifest = {}
    mpath = os.path.join(folder, "theme.json")
    if os.path.exists(mpath):
        try:
            with open(mpath, encoding="utf-8") as f:
                manifest = json.load(f)
            if not isinstance(manifest, dict):
                err("theme.json must be a JSON object")
                manifest = {}
        except (ValueError, OSError) as e:
            err(f"theme.json couldn't be read: {e}")
    else:
        warn("no theme.json: the theme will use the folder name and default colors and fonts")

    for k in manifest:
        if k not in TOP_KEYS:
            warn(f"theme.json: unknown key '{k}' (ignored)")
    if not manifest.get("name"):
        warn("theme.json: no 'name'; Settings will show the folder name")

    colors = dict(DEFAULT_COLORS)
    for k, v in (manifest.get("colors") or {}).items():
        if k not in DEFAULT_COLORS:
            warn(f"colors: unknown key '{k}' (ignored)")
        elif not isinstance(v, str) or not HEX.match(v):
            err(f"colors.{k}: '{v}' is not #RRGGBB or #RRGGBBAA")
        else:
            colors[k] = v if v.startswith("#") else "#" + v
    # Things drawn straight on the background fall back to onBackground when too faint there.
    for key, where in (("accent", "the Fruit Ladder heading"), ("ink", "ladder outlines")):
        if contrast(colors[key][:7], colors["background"][:7]) < 3:
            warn(f"{key} is low-contrast on background, so {where} will use onBackground instead")
    for text, bg, where in CONTRAST_PAIRS:
        ratio = contrast(colors[text][:7], colors[bg][:7])
        if ratio < 3:
            err(f"contrast {text} on {bg} is {ratio:.1f}:1 ({where}); needs 4.5:1")
        elif ratio < 4.5:
            warn(f"contrast {text} on {bg} is {ratio:.1f}:1 ({where}); aim for 4.5:1")

    cf = manifest.get("fruitCircleFraction", DEFAULT_CIRCLE_FRACTION)
    if not isinstance(cf, (int, float)) or not 0.2 <= cf <= 1:
        err(f"fruitCircleFraction {cf!r} must be a number from 0.2 to 1")
        cf = DEFAULT_CIRCLE_FRACTION
    fractions = [cf] * 11
    fruits = manifest.get("fruits")
    if fruits is not None:
        if not isinstance(fruits, list) or len(fruits) > 11:
            err("fruits must be a list of at most 11 entries (smallest fruit first)")
            fruits = []
        for i, f in enumerate(fruits):
            if not isinstance(f, dict):
                err(f"fruits[{i}] must be an object")
                continue
            if "juiceColor" in f and not (isinstance(f["juiceColor"], str) and HEX.match(f["juiceColor"])):
                err(f"fruits[{i}].juiceColor '{f['juiceColor']}' is not a hex color")
            if "name" in f and not (isinstance(f["name"], str) and f["name"].strip()):
                err(f"fruits[{i}].name must be a non-empty string")
            if "circleFraction" in f:
                c = f["circleFraction"]
                if isinstance(c, (int, float)) and 0.2 <= c <= 1:
                    fractions[i] = c
                else:
                    err(f"fruits[{i}].circleFraction {c!r} must be 0.2 to 1")

    for k, v in (manifest.get("blend") or {}).items():
        if k not in {"fruits", "particles", "crateFront", "crateBack"}:
            warn(f"blend: unknown key '{k}'")
        elif v not in {"alpha", "add"}:
            err(f"blend.{k}: '{v}' must be 'alpha' or 'add'")

    fonts = manifest.get("fonts") or {}
    for name in fonts.get("files") or []:
        p = safe_join(folder, name)
        if not p or not os.path.exists(p):
            err(f"fonts.files: '{name}' not found in the theme folder")
        elif not name.lower().endswith((".ttf", ".otf")):
            warn(f"fonts.files: '{name}' is not .ttf/.otf")
    if fonts.get("files") and not (fonts.get("display") or fonts.get("body")):
        warn("fonts: files are listed but neither 'display' nor 'body' names a face")

    # --- image files ---
    files = {}
    for entry in sorted(os.listdir(folder)):
        base, ext = os.path.splitext(entry)
        ext = ext.lstrip(".").lower()
        if ext not in IMAGE_EXTS:
            continue
        key = base.lower()
        if key not in ASSETS:
            warn(f"'{entry}' isn't a theme asset name (ignored unless mapped in 'images')")
            continue
        if key in files:
            warn(f"both '{os.path.basename(files[key])}' and '{entry}' exist for {key}; only one is used")
        files[key] = os.path.join(folder, entry)
    for key, name in (manifest.get("images") or {}).items():
        if key.lower() not in ASSETS:
            warn(f"images: unknown asset '{key}'")
        p = safe_join(folder, name)
        if not p or not os.path.exists(p):
            err(f"images.{key}: '{name}' not found inside the theme folder")
        else:
            files[key.lower()] = p

    if not files:
        warn("no images: this theme only changes colors, fonts and names")

    for key, path in sorted(files.items()):
        size = image_size(path)
        name = os.path.basename(path)
        if size is None:
            if not path.lower().endswith((".pdf", ".svg")):
                err(f"{name}: couldn't read the image")
            continue
        w, h = size
        if key.startswith("fruit_"):
            t = int(key[-2:])
            if abs(w - h) > 1:
                err(f"{name}: fruit images must be square (is {w}x{h})")
            circle = w * fractions[t - 1]
            want = FRUIT_DIAMETERS[t - 1] * 12
            if circle < want * 0.75:
                warn(f"{name}: collision circle is {circle:.0f} px; use at least {want} px "
                     f"({FRUIT_DIAMETERS[t - 1]} units x 12 px) so it stays sharp")
        elif key.startswith("symbol_") or key == "icon":
            if abs(w - h) > 1:
                err(f"{name}: must be square (is {w}x{h})")
            if key == "icon" and w < 512:
                warn(f"{name}: icon is {w} px; use 512 or larger")
        elif key in ("crate_back", "crate_front"):
            aspect = w / h
            if abs(aspect - CRATE_ASPECT) / CRATE_ASPECT > 0.02:
                warn(f"{name}: aspect {aspect:.3f} differs from the crate's {CRATE_ASPECT:.3f}; "
                     f"it will be stretched (template size 1792x2216)")
            if w < 900:
                warn(f"{name}: {w} px wide; use about 1792 so it stays sharp")
        elif key == "background":
            if w < 1920 or h < 1080:
                warn(f"{name}: {w}x{h}; use at least 2880x1800 to cover large windows")

    tiers = [t for t in range(1, 12) if f"fruit_{t:02d}" in files]
    if 0 < len(tiers) < 11:
        missing = ", ".join(FRUIT_NAMES[t - 1] for t in range(1, 12) if t not in tiers)
        warn(f"only {len(tiers)} of 11 fruit images; built-in art is used for {missing}")

    # --- report ---
    title = manifest.get("name") or os.path.basename(os.path.normpath(folder))
    print(f"Theme: {title}  ({len(files)} images)")
    for m in errors:
        print(f"  ERROR  {m}")
    for m in warnings:
        print(f"  WARN   {m}")
    if not errors and not warnings:
        print("  OK     no problems found")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
