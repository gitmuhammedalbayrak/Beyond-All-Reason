#!/usr/bin/env python3
"""Optional luminance-preserving diffuse texture tinting CLI for BAR-TR-Steampunk.

Targets ONLY diffuse color textures for Türkler (arm*color*.{dds,png}) and
Siyonistler (cor*color*.{dds,png}). Explicitly skips *_normal.* and *_other.*
maps and never touches objects3d/ or geometry.
"""

from __future__ import annotations

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Optional, Tuple

try:
    from PIL import Image
except ImportError:  # pragma: no cover - handled gracefully at runtime
    Image = None  # type: ignore[assignment]


FACTION_PALETTES: Dict[str, Tuple[int, int, int]] = {
    # Copper #B87333 for Türkler (arm)
    "turkler": (0xB8, 0x73, 0x33),
    # Brass #C5A059 for Siyonistler (cor)
    "siyonistler": (0xC5, 0xA0, 0x59),
}

DIFFUSE_PATTERNS: Dict[str, re.Pattern[str]] = {
    "turkler": re.compile(r"^arm.*color.*\.(dds|png)$", re.IGNORECASE),
    "siyonistler": re.compile(r"^cor.*color.*\.(dds|png)$", re.IGNORECASE),
}

FACTION_PREFIX_PATTERN = re.compile(r"^(arm|cor)", re.IGNORECASE)
SKIP_MAP_PATTERN = re.compile(r"(_normal|_other)(_|$)", re.IGNORECASE)


def build_luminance_luts(rgb: Tuple[int, int, int]) -> Tuple[List[int], List[int], List[int]]:
    """Build per-channel 256-entry LUTs that preserve Rec.601 luminance."""
    tr, tg, tb = rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0
    target_lum = 0.299 * tr + 0.587 * tg + 0.114 * tb
    if target_lum <= 1e-6:
        identity = list(range(256))
        return identity, identity, identity

    sr, sg, sb = tr / target_lum, tg / target_lum, tb / target_lum
    lut_r = [min(255, max(0, int(round(i * sr)))) for i in range(256)]
    lut_g = [min(255, max(0, int(round(i * sg)))) for i in range(256)]
    lut_b = [min(255, max(0, int(round(i * sb)))) for i in range(256)]
    return lut_r, lut_g, lut_b


def classify_file(path: Path, faction_filter: str) -> Tuple[str, Optional[str]]:
    """Return ('match'|'skip'|'ignore', faction_name_or_none)."""
    name = path.name
    stem = path.stem

    if not path.is_file():
        return "ignore", None

    if SKIP_MAP_PATTERN.search(stem):
        if FACTION_PREFIX_PATTERN.match(name):
            return "skip", None
        return "ignore", None

    target_factions = (
        ("turkler", "siyonistler") if faction_filter == "all" else (faction_filter,)
    )
    for faction in target_factions:
        if DIFFUSE_PATTERNS[faction].match(name):
            return "match", faction

    return "ignore", None


def find_imagemagick() -> Optional[List[str]]:
    magick = shutil.which("magick")
    if magick:
        return [magick]
    convert = shutil.which("convert")
    if convert:
        return [convert]
    return None


def save_image(img: "Image.Image", out_path: Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    suffix = out_path.suffix.lower()

    if suffix != ".dds":
        img.save(out_path)
        return

    # Try Pillow native save first; fall back to ImageMagick for DDS encoding.
    try:
        img.save(out_path, format="DDS")
        return
    except Exception:
        pass

    im_cmd = find_imagemagick()
    if not im_cmd:
        raise RuntimeError(
            f"Pillow cannot encode DDS and neither 'magick' nor 'convert' is installed for {out_path}"
        )

    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        img.save(tmp_path, format="PNG")
        cmd = [*im_cmd, str(tmp_path), "-define", "dds:compression=dxt5", str(out_path)]
        subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    finally:
        if tmp_path.exists():
            tmp_path.unlink()


def tint_image(img: "Image.Image", rgb: Tuple[int, int, int], strength: float) -> "Image.Image":
    has_alpha = img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info)
    alpha = img.convert("RGBA").getchannel("A") if has_alpha else None
    rgb_img = img.convert("RGB")

    lum = rgb_img.convert("L")
    lut_r, lut_g, lut_b = build_luminance_luts(rgb)
    tinted_rgb = Image.merge(
        "RGB",
        (lum.point(lut_r), lum.point(lut_g), lum.point(lut_b)),
    )
    blended = Image.blend(rgb_img, tinted_rgb, strength)

    if alpha is not None:
        r, g, b = blended.split()
        return Image.merge("RGBA", (r, g, b, alpha))
    return blended


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Optional luminance-preserving diffuse texture tinting tool for BAR-TR-Steampunk."
    )
    parser.add_argument(
        "--input-dir",
        type=Path,
        default=Path("unittextures"),
        help="Input texture directory (default: unittextures)",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("dist/tinted_textures"),
        help="Output directory when not using --in-place (default: dist/tinted_textures)",
    )
    parser.add_argument(
        "--faction",
        choices=("turkler", "siyonistler", "all"),
        default="all",
        help="Faction palette to apply (default: all)",
    )
    parser.add_argument(
        "--strength",
        type=float,
        default=0.35,
        help="Tint blend strength in [0.0, 1.0] (default: 0.35)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="List matched and skipped textures without writing output files",
    )
    parser.add_argument(
        "--in-place",
        action="store_true",
        default=False,
        help="Overwrite input files in place (explicit opt-in required)",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)

    if not (0.0 <= args.strength <= 1.0):
        print(f"ERROR: --strength must be between 0.0 and 1.0, got {args.strength}", file=sys.stderr)
        return 2

    if not args.input_dir.is_dir():
        print(f"ERROR: Input directory does not exist: {args.input_dir}", file=sys.stderr)
        return 2

    matched: List[Tuple[Path, str]] = []
    skipped: List[Path] = []

    for entry in sorted(args.input_dir.iterdir(), key=lambda p: p.name.lower()):
        status, faction = classify_file(entry, args.faction)
        if status == "match" and faction is not None:
            matched.append((entry, faction))
        elif status == "skip":
            skipped.append(entry)

    out_dir = args.input_dir if args.in_place else args.output_dir

    print(
        f"BAR-TR-Steampunk tint_textures | input={args.input_dir} | output={out_dir} "
        f"| faction={args.faction} | strength={args.strength:.2f} | dry_run={args.dry_run}"
    )

    for path in skipped:
        print(f"[SKIP]  {path.name} (normal/other map)")

    for path, faction in matched:
        dest = path if args.in_place else out_dir / path.name
        rgb = FACTION_PALETTES[faction]
        hex_code = f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"
        if args.dry_run:
            print(f"[MATCH] {path.name} -> {dest} (faction={faction}, palette={hex_code})")
            continue

        if Image is None:
            print("ERROR: Pillow (PIL) is required when not using --dry-run.", file=sys.stderr)
            return 1

        with Image.open(path) as img:
            result = tint_image(img, rgb, args.strength)
        save_image(result, dest)
        print(f"[TINT]  {path.name} -> {dest} (faction={faction}, palette={hex_code})")

    print(f"Summary: matched={len(matched)}, skipped={len(skipped)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
