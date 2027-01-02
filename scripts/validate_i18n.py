#!/usr/bin/env python3
"""Validate BAR-TR-Steampunk localization files and names_map.json.

Stdlib-only validator checking:
- data/names_map.json UTF-8/JSON syntax and required top-level schema
- language/tr/*.json file & key parity against language/en/*.json
- value type parity
- placeholder parity (%{name}, %s, %d, %.1f, {0}, {var})
- newline count parity
- faction names (units.factions.arm == "Türkler", units.factions.cor == "Siyonistler")
- zero leftover occurrences of "Armada" or "Cortex" in TR display strings
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

REQUIRED_NAMES_MAP_KEYS = (
    "meta",
    "factions",
    "terminology_rules",
    "units",
    "interface_overrides",
)

REQUIRED_META_KEYS = (
    "package",
    "version",
    "default_locale",
    "fallback_locale",
)

PLACEHOLDER_RE = re.compile(
    r"%\{[^}]+\}|%(?:\d+\$)?[-+0#]*(?:\d+)?(?:\.\d+)?[sdif]|(?<!\{)\{[a-zA-Z0-9_]+\}(?!\})"
)

LEFTOVER_FACTION_RE = re.compile(r"\b(armada|cortex)\b", re.IGNORECASE)


def parse_args() -> argparse.Namespace:
    default_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Validate BAR-TR-Steampunk i18n")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_root,
        help="Path to BAR.sdd repository root",
    )
    return parser.parse_args()


def walk_leaves(obj: Any, prefix: str = "") -> dict[str, Any]:
    out: dict[str, Any] = {}
    if isinstance(obj, dict):
        for k, v in obj.items():
            path = f"{prefix}.{k}" if prefix else str(k)
            out.update(walk_leaves(v, path))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            path = f"{prefix}[{i}]"
            out.update(walk_leaves(v, path))
    else:
        out[prefix] = obj
    return out


def extract_placeholders(text: str) -> list[str]:
    # Neutralize escaped literal percent signs (%%) before matching printf tokens.
    cleaned = text.replace("%%", "")
    return sorted(PLACEHOLDER_RE.findall(cleaned))


def validate_names_map(path: Path, errors: list[str]) -> dict[str, Any] | None:
    if not path.is_file():
        errors.append(f"Eksik dosya: {path}")
        return None
    try:
        raw = path.read_text(encoding="utf-8")
        data = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        errors.append(f"data/names_map.json geçersiz UTF-8/JSON: {exc}")
        return None

    if not isinstance(data, dict):
        errors.append("data/names_map.json kök yapısı nesne (dict) olmalı")
        return None

    for key in REQUIRED_NAMES_MAP_KEYS:
        if key not in data:
            errors.append(f"data/names_map.json eksik üst anahtar: '{key}'")

    meta = data.get("meta")
    if isinstance(meta, dict):
        for mk in REQUIRED_META_KEYS:
            if mk not in meta:
                errors.append(f"data/names_map.json meta eksik anahtar: '{mk}'")
    else:
        errors.append("data/names_map.json 'meta' nesne (dict) olmalı")

    factions = data.get("factions")
    if isinstance(factions, dict):
        for code, expected_tr in (("arm", "Türkler"), ("cor", "Siyonistler")):
            entry = factions.get(code)
            if not isinstance(entry, dict) or entry.get("tr") != expected_tr:
                errors.append(
                    f"data/names_map.json factions.{code}.tr '{expected_tr}' olmalı"
                )
    else:
        errors.append("data/names_map.json 'factions' nesne (dict) olmalı")

    rules = data.get("terminology_rules")
    if isinstance(rules, list):
        for idx, rule in enumerate(rules):
            if not isinstance(rule, dict) or "pattern" not in rule or "replacement" not in rule:
                errors.append(f"terminology_rules[{idx}] 'pattern' ve 'replacement' içermeli")
                continue
            try:
                re.compile(rule["pattern"])
            except re.error as exc:
                errors.append(f"terminology_rules[{idx}] geçersiz regex: {exc}")
    else:
        errors.append("data/names_map.json 'terminology_rules' liste (list) olmalı")

    return data


def main() -> int:
    args = parse_args()
    repo_root: Path = args.repo_root.resolve()
    en_dir = repo_root / "language" / "en"
    tr_dir = repo_root / "language" / "tr"
    names_map_path = repo_root / "data" / "names_map.json"

    errors: list[str] = []
    warnings: list[str] = []

    names_map = validate_names_map(names_map_path, errors)

    if not en_dir.is_dir():
        errors.append(f"Eksik dizin: {en_dir}")
    if not tr_dir.is_dir():
        errors.append(f"Eksik dizin: {tr_dir}")
    if errors:
        for err in errors:
            print(f"HATA: {err}", file=sys.stderr)
        return 1

    en_files = sorted(p.name for p in en_dir.glob("*.json"))
    tr_files = sorted(p.name for p in tr_dir.glob("*.json"))

    missing_files = sorted(set(en_files) - set(tr_files))
    extra_files = sorted(set(tr_files) - set(en_files))
    for mf in missing_files:
        errors.append(f"Eksik çeviri dosyası: language/tr/{mf}")
    for ef in extra_files:
        warnings.append(f"Fazladan çeviri dosyası: language/tr/{ef}")

    total_keys = 0
    total_placeholder_issues = 0
    total_leftovers = 0
    total_newline_warnings = 0

    for filename in en_files:
        if filename in missing_files:
            continue
        en_path = en_dir / filename
        tr_path = tr_dir / filename

        try:
            en_data = json.loads(en_path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"language/en/{filename} okunamadı: {exc}")
            continue

        try:
            tr_data = json.loads(tr_path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"language/tr/{filename} geçersiz UTF-8/JSON: {exc}")
            continue

        en_leaves = walk_leaves(en_data)
        tr_leaves = walk_leaves(tr_data)
        total_keys += len(en_leaves)

        missing_keys = sorted(set(en_leaves) - set(tr_leaves))
        extra_keys = sorted(set(tr_leaves) - set(en_leaves))
        for mk in missing_keys[:20]:
            errors.append(f"{filename}: eksik anahtar '{mk}'")
        if len(missing_keys) > 20:
            errors.append(f"{filename}: toplam {len(missing_keys)} eksik anahtar")

        if extra_keys:
            warnings.append(f"{filename}: {len(extra_keys)} fazladan anahtar")

        for key in sorted(set(en_leaves) & set(tr_leaves)):
            ev = en_leaves[key]
            tv = tr_leaves[key]
            if type(ev) is not type(tv):
                errors.append(
                    f"{filename}:{key}: tip uyuşmazlığı (en={type(ev).__name__}, tr={type(tv).__name__})"
                )
                continue

            if not isinstance(ev, str):
                continue

            pe = extract_placeholders(ev)
            pt = extract_placeholders(tv)
            if pe != pt:
                total_placeholder_issues += 1
                errors.append(
                    f"{filename}:{key}: yer tutucu uyuşmazlığı (en={pe}, tr={pt})"
                )

            if ev.count("\n") != tv.count("\n"):
                total_newline_warnings += 1
                warnings.append(
                    f"{filename}:{key}: satır sonu farkı (en={ev.count(chr(10))}, tr={tv.count(chr(10))})"
                )

            match = LEFTOVER_FACTION_RE.search(tv)
            if match:
                total_leftovers += 1
                errors.append(
                    f"{filename}:{key}: eski fraksiyon adı kaldı ('{match.group(0)}')"
                )

        if filename == "units.json":
            factions = tr_data.get("units", {}).get("factions", {})
            if factions.get("arm") != "Türkler":
                errors.append(
                    f"units.json: units.factions.arm 'Türkler' olmalı, bulunan: {factions.get('arm')!r}"
                )
            if factions.get("cor") != "Siyonistler":
                errors.append(
                    f"units.json: units.factions.cor 'Siyonistler' olmalı, bulunan: {factions.get('cor')!r}"
                )

    unit_count = len(names_map.get("units", {})) if names_map else 0
    print(
        f"[validate_i18n] Dosya: {len(en_files)}/{len(en_files) - len(missing_files)} | "
        f"Anahtar: {total_keys} | Birim eşleme: {unit_count} | "
        f"Yer tutucu hatası: {total_placeholder_issues} | "
        f"Kalan Armada/Cortex: {total_leftovers} | "
        f"Uyarı: {len(warnings)}"
    )
    for w in warnings[:10]:
        print(f"UYARI: {w}")
    if len(warnings) > 10:
        print(f"UYARI: ... toplam {len(warnings)} uyarı")

    if errors:
        for err in errors[:30]:
            print(f"HATA: {err}", file=sys.stderr)
        if len(errors) > 30:
            print(f"HATA: ... toplam {len(errors)} hata", file=sys.stderr)
        print("SONUÇ: BAŞARISIZ", file=sys.stderr)
        return 1

    print("SONUÇ: GEÇTİ (0 hata)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
