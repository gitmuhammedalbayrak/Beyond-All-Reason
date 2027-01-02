#!/usr/bin/env python3
"""Validate BAR-TR-Steampunk localization files and names_map.json.

Stdlib-only multi-locale validator checking:
- data/names_map.json (for 'tr') or data/locales/<code>.json UTF-8/JSON syntax & schema
- language/<code>/*.json file & key parity against language/en/*.json
- value type parity
- placeholder parity (%{name}, %s, %d, %.1f, {0}, {var})
- newline count parity
- faction names (units.factions.arm == "Türkler", units.factions.cor == "Siyonistler" for 'tr')
- zero leftover occurrences of "Armada" or "Cortex" in TR display strings
- optional --strict-untranslated check ensuring 0 unit/feature names match English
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

# Internal engine/universal tokens allowed to match English when checking strictness
STRICT_UNIT_ALLOWLIST: set[str] = set()


def parse_args() -> argparse.Namespace:
    default_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Validate BAR-TR-Steampunk i18n")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_root,
        help="Path to BAR.sdd repository root",
    )
    parser.add_argument(
        "--locale",
        default="tr",
        help="Target locale code to validate (default: tr)",
    )
    parser.add_argument(
        "--strict-untranslated",
        action="store_true",
        help="Fail if any unit/feature name remains identical to English",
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
    cleaned = text.replace("%%", "")
    return sorted(PLACEHOLDER_RE.findall(cleaned))


def validate_names_map(
    path: Path, locale: str, errors: list[str]
) -> dict[str, Any] | None:
    if not path.is_file():
        errors.append(f"Eksik dosya: {path}")
        return None
    try:
        raw = path.read_text(encoding="utf-8")
        data = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        errors.append(f"{path.name} geçersiz UTF-8/JSON: {exc}")
        return None

    if not isinstance(data, dict):
        errors.append(f"{path.name} kök yapısı nesne (dict) olmalı")
        return None

    for key in REQUIRED_NAMES_MAP_KEYS:
        if key not in data:
            errors.append(f"{path.name} eksik üst anahtar: '{key}'")

    meta = data.get("meta")
    if isinstance(meta, dict):
        if locale == "tr":
            for mk in REQUIRED_META_KEYS:
                if mk not in meta:
                    errors.append(f"{path.name} meta eksik anahtar: '{mk}'")
    else:
        errors.append(f"{path.name} 'meta' nesne (dict) olmalı")

    if locale == "tr":
        factions = data.get("factions")
        if isinstance(factions, dict):
            for code, expected_tr in (("arm", "Türkler"), ("cor", "Siyonistler")):
                entry = factions.get(code)
                if not isinstance(entry, dict) or entry.get("tr") != expected_tr:
                    errors.append(
                        f"{path.name} factions.{code}.tr '{expected_tr}' olmalı"
                    )
        else:
            errors.append(f"{path.name} 'factions' nesne (dict) olmalı")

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
        errors.append(f"{path.name} 'terminology_rules' liste (list) olmalı")

    return data


def main() -> int:
    args = parse_args()
    locale: str = args.locale
    repo_root: Path = args.repo_root.resolve()
    en_dir = repo_root / "language" / "en"
    loc_dir = repo_root / "language" / locale
    names_map_path = (
        repo_root / "data" / "names_map.json"
        if locale == "tr"
        else repo_root / "data" / "locales" / f"{locale}.json"
    )

    errors: list[str] = []
    warnings: list[str] = []

    names_map = None
    if names_map_path.is_file() or locale == "tr":
        names_map = validate_names_map(names_map_path, locale, errors)

    registry_path = repo_root / "language" / "locales.json"
    if registry_path.is_file():
        try:
            reg = json.loads(registry_path.read_text(encoding="utf-8"))
            if not isinstance(reg, dict) or not isinstance(reg.get("locales"), dict):
                errors.append("language/locales.json 'locales' nesnesi içermeli")
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"language/locales.json geçersiz UTF-8/JSON: {exc}")

    if not en_dir.is_dir():
        errors.append(f"Eksik dizin: {en_dir}")
    if not loc_dir.is_dir():
        errors.append(f"Eksik dizin: {loc_dir}")
    if errors:
        for err in errors:
            print(f"HATA: {err}", file=sys.stderr)
        return 1

    en_files = sorted(p.name for p in en_dir.glob("*.json"))
    loc_files = sorted(p.name for p in loc_dir.glob("*.json"))

    missing_files = sorted(set(en_files) - set(loc_files))
    extra_files = sorted(set(loc_files) - set(en_files))
    for mf in missing_files:
        errors.append(f"Eksik çeviri dosyası: language/{locale}/{mf}")
    for ef in extra_files:
        warnings.append(f"Fazladan çeviri dosyası: language/{locale}/{ef}")

    total_keys = 0
    total_placeholder_issues = 0
    total_leftovers = 0
    total_newline_warnings = 0
    total_untranslated_names = 0

    for filename in en_files:
        if filename in missing_files:
            continue
        en_path = en_dir / filename
        loc_path = loc_dir / filename

        try:
            en_data = json.loads(en_path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"language/en/{filename} okunamadı: {exc}")
            continue

        try:
            loc_data = json.loads(loc_path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"language/{locale}/{filename} geçersiz UTF-8/JSON: {exc}")
            continue

        en_leaves = walk_leaves(en_data)
        loc_leaves = walk_leaves(loc_data)
        total_keys += len(en_leaves)

        missing_keys = sorted(set(en_leaves) - set(loc_leaves))
        extra_keys = sorted(set(loc_leaves) - set(en_leaves))
        for mk in missing_keys[:20]:
            errors.append(f"{filename}: eksik anahtar '{mk}'")
        if len(missing_keys) > 20:
            errors.append(f"{filename}: toplam {len(missing_keys)} eksik anahtar")

        if extra_keys:
            warnings.append(f"{filename}: {len(extra_keys)} fazladan anahtar")

        for key in sorted(set(en_leaves) & set(loc_leaves)):
            ev = en_leaves[key]
            tv = loc_leaves[key]
            if type(ev) is not type(tv):
                errors.append(
                    f"{filename}:{key}: tip uyuşmazlığı (en={type(ev).__name__}, {locale}={type(tv).__name__})"
                )
                continue

            if not isinstance(ev, str):
                continue

            pe = extract_placeholders(ev)
            pt = extract_placeholders(tv)
            if pe != pt:
                total_placeholder_issues += 1
                errors.append(
                    f"{filename}:{key}: yer tutucu uyuşmazlığı (en={pe}, {locale}={pt})"
                )

            if ev.count("\n") != tv.count("\n"):
                total_newline_warnings += 1
                warnings.append(
                    f"{filename}:{key}: satır sonu farkı (en={ev.count(chr(10))}, {locale}={tv.count(chr(10))})"
                )

            if locale == "tr":
                match = LEFTOVER_FACTION_RE.search(tv)
                if match:
                    total_leftovers += 1
                    errors.append(
                        f"{filename}:{key}: eski fraksiyon adı kaldı ('{match.group(0)}')"
                    )

        if filename == "units.json":
            if locale == "tr":
                factions = loc_data.get("units", {}).get("factions", {})
                if factions.get("arm") != "Türkler":
                    errors.append(
                        f"units.json: units.factions.arm 'Türkler' olmalı, bulunan: {factions.get('arm')!r}"
                    )
                if factions.get("cor") != "Siyonistler":
                    errors.append(
                        f"units.json: units.factions.cor 'Siyonistler' olmalı, bulunan: {factions.get('cor')!r}"
                    )

            en_names = en_data.get("units", {}).get("names", {})
            loc_names = loc_data.get("units", {}).get("names", {})
            for unit_id, en_val in sorted(en_names.items()):
                if unit_id in STRICT_UNIT_ALLOWLIST:
                    continue
                if loc_names.get(unit_id) == en_val:
                    total_untranslated_names += 1
                    if args.strict_untranslated:
                        errors.append(
                            f"units.json:units.names.{unit_id}: İngilizce ile aynı ('{en_val}')"
                        )

        if filename == "features.json" and args.strict_untranslated:
            en_fnames = en_data.get("features", {}).get("names", {})
            loc_fnames = loc_data.get("features", {}).get("names", {})
            for fid, en_val in sorted(en_fnames.items()):
                if loc_fnames.get(fid) == en_val:
                    total_untranslated_names += 1
                    errors.append(
                        f"features.json:features.names.{fid}: İngilizce ile aynı ('{en_val}')"
                    )

    unit_count = len(names_map.get("units", {})) if names_map else 0
    print(
        f"[validate_i18n:{locale}] Dosya: {len(en_files)}/{len(en_files) - len(missing_files)} | "
        f"Anahtar: {total_keys} | Birim eşleme: {unit_count} | "
        f"Yer tutucu hatası: {total_placeholder_issues} | "
        f"İngilizce kalan ad: {total_untranslated_names} | "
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
