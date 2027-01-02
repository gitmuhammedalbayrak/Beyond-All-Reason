#!/usr/bin/env python3
"""Apply BAR-TR-Steampunk multi-locale rules and overrides to language/<code>/*.json.

Stdlib-only, idempotent. Preserves existing translations, backfills any missing
keys from language/en/*.json, applies terminology rules with placeholder and URL
protection, and applies curated faction, unit, feature, command, tips, and
interface overrides.

Default locale 'tr' reads data/names_map.json (backward compatible).
Any other locale '<code>' reads data/locales/<code>.json when present.
Developers can scaffold a brand-new language with:
    python3 scripts/apply_localization.py --init-locale az --native-name "Azərbaycan"
"""

from __future__ import annotations

import argparse
import copy
import json
import re
import sys
from pathlib import Path
from typing import Any

PROTECTED_TOKEN_RE = re.compile(
    r"(https?://\S+|%\{[^}]+\}|%(?:\d+\$)?[-+0#]*(?:\d+)?(?:\.\d+)?[sdif]|%%|\{[a-zA-Z0-9_]+\})"
)


def parse_args() -> argparse.Namespace:
    default_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="Apply localization maps to language/<code>/*.json"
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_root,
        help="Path to BAR.sdd repository root",
    )
    parser.add_argument(
        "--locale",
        default="tr",
        help="Target locale code (default: tr)",
    )
    parser.add_argument(
        "--all-locales",
        action="store_true",
        help="Apply maps for every configured locale (tr + data/locales/*.json)",
    )
    parser.add_argument(
        "--init-locale",
        default="",
        help="Scaffold a new locale under language/<code>/ and data/locales/<code>.json",
    )
    parser.add_argument(
        "--native-name",
        default="",
        help="Native display name used with --init-locale (e.g. 'Azərbaycan')",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Compute changes without writing any files",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit with status 1 if any file would change (implies --dry-run)",
    )
    parser.add_argument(
        "--stats",
        action="store_true",
        help="Print detailed Turkish summary statistics",
    )
    return parser.parse_args()


def load_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def dump_json_text(data: Any) -> str:
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def compile_rules(rules: list[dict[str, Any]]) -> list[tuple[re.Pattern[str], str]]:
    compiled: list[tuple[re.Pattern[str], str]] = []
    for entry in rules:
        flags = 0
        flag_str = str(entry.get("flags", ""))
        if "i" in flag_str:
            flags |= re.IGNORECASE
        if "m" in flag_str:
            flags |= re.MULTILINE
        if "s" in flag_str:
            flags |= re.DOTALL
        compiled.append((re.compile(entry["pattern"], flags), entry["replacement"]))
    return compiled


def apply_rules_protected(
    text: str, compiled_rules: list[tuple[re.Pattern[str], str]]
) -> tuple[str, int]:
    """Apply regex terminology rules while leaving placeholders and URLs untouched."""
    if not compiled_rules:
        return text, 0
    parts = PROTECTED_TOKEN_RE.split(text)
    changes = 0
    for idx in range(0, len(parts), 2):
        seg = parts[idx]
        if not seg:
            continue
        new_seg = seg
        for pattern, replacement in compiled_rules:
            new_seg, count = pattern.subn(replacement, new_seg)
            changes += count
        parts[idx] = new_seg
    return "".join(parts), changes


def count_leaves(node: Any) -> int:
    if isinstance(node, dict):
        return sum(count_leaves(v) for v in node.values())
    if isinstance(node, list):
        return sum(count_leaves(v) for v in node)
    return 1


def merge_backfill_and_transform(
    en_node: Any,
    loc_node: Any,
    has_loc: bool,
    compiled_rules: list[tuple[re.Pattern[str], str]],
    stats: dict[str, int],
) -> Any:
    if isinstance(en_node, dict):
        result: dict[str, Any] = {}
        loc_dict = loc_node if has_loc and isinstance(loc_node, dict) else {}
        for key, en_val in en_node.items():
            if key in loc_dict:
                result[key] = merge_backfill_and_transform(
                    en_val, loc_dict[key], True, compiled_rules, stats
                )
            else:
                stats["backfilled"] += count_leaves(en_val)
                result[key] = merge_backfill_and_transform(
                    en_val, en_val, False, compiled_rules, stats
                )
        if has_loc and isinstance(loc_node, dict):
            for key, loc_val in loc_node.items():
                if key not in result:
                    result[key] = copy.deepcopy(loc_val)
        return result

    if isinstance(en_node, list):
        if has_loc and isinstance(loc_node, list) and len(loc_node) == len(en_node):
            return [
                merge_backfill_and_transform(ev, tv, True, compiled_rules, stats)
                for ev, tv in zip(en_node, loc_node)
            ]
        return [
            merge_backfill_and_transform(ev, ev, False, compiled_rules, stats)
            for ev in en_node
        ]

    value = loc_node if has_loc and type(loc_node) is type(en_node) else en_node
    if has_loc and type(loc_node) is not type(en_node):
        stats["type_fixed"] += 1
    if isinstance(value, str):
        stats["strings_scanned"] += 1
        new_value, count = apply_rules_protected(value, compiled_rules)
        if count > 0 and new_value != value:
            stats["rule_replacements"] += count
        return new_value
    return value


def has_dotted_key(data: dict[str, Any], dotted_key: str) -> bool:
    cur: Any = data
    for part in dotted_key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return False
        cur = cur[part]
    return True


def set_dotted_key(data: dict[str, Any], dotted_key: str, value: Any) -> bool:
    parts = dotted_key.split(".")
    cur: Any = data
    for part in parts[:-1]:
        if not isinstance(cur, dict) or part not in cur:
            return False
        cur = cur[part]
    last = parts[-1]
    if not isinstance(cur, dict) or last not in cur:
        return False
    if cur[last] == value:
        return False
    cur[last] = value
    return True


def apply_overrides(
    filename: str,
    locale: str,
    en_data: dict[str, Any],
    loc_data: dict[str, Any],
    names_map: dict[str, Any],
    stats: dict[str, int],
) -> None:
    if filename == "units.json":
        factions = names_map.get("factions", {})
        for code, info in factions.items():
            label = info.get(locale) or info.get("label") or info.get("tr") if locale == "tr" else info.get(locale)
            if label and has_dotted_key(en_data, f"units.factions.{code}"):
                if set_dotted_key(loc_data, f"units.factions.{code}", label):
                    stats["faction_overrides"] += 1

        units_map = names_map.get("units", {})
        name_key = "tr_name" if locale == "tr" else "name"
        desc_key = "tr_desc" if locale == "tr" else "desc"
        for unit_id, info in units_map.items():
            loc_name = info.get(name_key) or info.get("name")
            loc_desc = info.get(desc_key) or info.get("desc")
            if loc_name and has_dotted_key(en_data, f"units.names.{unit_id}"):
                if set_dotted_key(loc_data, f"units.names.{unit_id}", loc_name):
                    stats["unit_name_overrides"] += 1
            if loc_desc and has_dotted_key(en_data, f"units.descriptions.{unit_id}"):
                if set_dotted_key(loc_data, f"units.descriptions.{unit_id}", loc_desc):
                    stats["unit_desc_overrides"] += 1

    section_map = {
        "interface.json": ("interface_overrides", "interface_overrides"),
        "features.json": ("features_overrides", "feature_overrides"),
        "commands.json": ("commands_overrides", "command_overrides"),
        "tips.json": ("tips_overrides", "tip_overrides"),
    }
    if filename in section_map:
        map_key, stat_key = section_map[filename]
        overrides = names_map.get(map_key, {})
        for dotted_key, value in overrides.items():
            if has_dotted_key(en_data, dotted_key):
                if set_dotted_key(loc_data, dotted_key, value):
                    stats[stat_key] += 1
            else:
                stats["skipped_missing_override_keys"] += 1


def resolve_map_path(repo_root: Path, locale: str) -> Path:
    if locale == "tr":
        return repo_root / "data" / "names_map.json"
    return repo_root / "data" / "locales" / f"{locale}.json"


def init_locale(repo_root: Path, locale: str, native_name: str, dry_run: bool) -> int:
    code = locale.strip().lower()
    if not re.fullmatch(r"[a-z]{2,3}(?:_[a-zA-Z]{2})?", code):
        print(f"HATA: Geçersiz dil kodu: {locale!r} (ör. 'az', 'de', 'pt_BR')", file=sys.stderr)
        return 1

    en_dir = repo_root / "language" / "en"
    target_dir = repo_root / "language" / code
    map_path = resolve_map_path(repo_root, code)
    registry_path = repo_root / "language" / "locales.json"
    display = native_name.strip() or code.upper()

    if not en_dir.is_dir():
        print(f"HATA: Kaynak dizin bulunamadı: {en_dir}", file=sys.stderr)
        return 1

    if dry_run:
        print(f"[init-locale DRY-RUN] Oluşturulacak: language/{code}/*.json, {map_path.relative_to(repo_root)}, registry={display}")
        return 0

    target_dir.mkdir(parents=True, exist_ok=True)
    copied = 0
    for en_path in sorted(en_dir.glob("*.json")):
        dst = target_dir / en_path.name
        if not dst.exists():
            dst.write_text(dump_json_text(load_json(en_path)), encoding="utf-8")
            copied += 1

    map_path.parent.mkdir(parents=True, exist_ok=True)
    if not map_path.exists():
        starter_map = {
            "meta": {
                "package": "bar-tr-steampunk",
                "locale": code,
                "native_name": display,
                "fallback_locale": "en",
            },
            "factions": {
                "arm": {code: "Armada"},
                "cor": {code: "Cortex"},
            },
            "terminology_rules": [],
            "units": {},
            "features_overrides": {},
            "commands_overrides": {},
            "tips_overrides": {},
            "interface_overrides": {},
        }
        map_path.write_text(dump_json_text(starter_map), encoding="utf-8")

    registry = {"default_locale": "tr", "fallback_locale": "en", "locales": {}}
    if registry_path.is_file():
        registry = load_json(registry_path)
    registry.setdefault("locales", {})
    registry["locales"][code] = {
        "code": code,
        "name": display,
        "native_name": display,
        "fallback": "en",
        "default_english_unit_names": False,
    }
    registry_path.write_text(dump_json_text(registry), encoding="utf-8")

    print(
        f"[init-locale] '{code}' ({display}) hazırlandı: "
        f"{copied} dosya kopyalandı, şablon: {map_path.relative_to(repo_root)}, "
        f"kayıt: language/locales.json"
    )
    return 0


def apply_for_locale(
    repo_root: Path,
    locale: str,
    dry_run: bool,
    show_stats: bool,
    is_check: bool,
) -> tuple[int, list[str]]:
    en_dir = repo_root / "language" / "en"
    loc_dir = repo_root / "language" / locale
    names_map_path = resolve_map_path(repo_root, locale)

    if not en_dir.is_dir():
        print(f"HATA: Bulunamadı: {en_dir}", file=sys.stderr)
        return 1, []
    if not names_map_path.is_file():
        print(f"HATA: Dil eşleme dosyası bulunamadı: {names_map_path}", file=sys.stderr)
        return 1, []

    if not dry_run:
        loc_dir.mkdir(parents=True, exist_ok=True)
    names_map = load_json(names_map_path)
    compiled_rules = compile_rules(names_map.get("terminology_rules", []))

    stats = {
        "files_total": 0,
        "files_changed": 0,
        "strings_scanned": 0,
        "backfilled": 0,
        "type_fixed": 0,
        "rule_replacements": 0,
        "faction_overrides": 0,
        "unit_name_overrides": 0,
        "unit_desc_overrides": 0,
        "interface_overrides": 0,
        "feature_overrides": 0,
        "command_overrides": 0,
        "tip_overrides": 0,
        "skipped_missing_override_keys": 0,
    }

    changed_files: list[str] = []

    for en_path in sorted(en_dir.glob("*.json")):
        stats["files_total"] += 1
        filename = en_path.name
        loc_path = loc_dir / filename

        en_data = load_json(en_path)
        if loc_path.is_file():
            orig_text = loc_path.read_text(encoding="utf-8")
            loc_data = json.loads(orig_text)
            has_loc = True
        else:
            orig_text = ""
            loc_data = {}
            has_loc = False

        merged = merge_backfill_and_transform(
            en_data, loc_data, has_loc, compiled_rules, stats
        )
        apply_overrides(filename, locale, en_data, merged, names_map, stats)
        new_text = dump_json_text(merged)

        if new_text != orig_text:
            stats["files_changed"] += 1
            changed_files.append(filename)
            if not dry_run:
                loc_path.write_text(new_text, encoding="utf-8")

    if show_stats or is_check or dry_run:
        mode = "KONTROL" if is_check else ("DENEME" if dry_run else "UYGULANDI")
        print(f"[apply_localization:{locale}] Mod: {mode}")
        print(
            f"  Dosya: {stats['files_changed']}/{stats['files_total']} değişti"
            + (f" ({', '.join(changed_files)})" if changed_files else "")
        )
        print(f"  Taranan metin: {stats['strings_scanned']}")
        print(
            f"  Tamamlanan eksik: {stats['backfilled']}, "
            f"tip düzeltme: {stats['type_fixed']}, "
            f"kural dönüşümü: {stats['rule_replacements']}"
        )
        print(
            f"  Üstüne yazma: fraksiyon={stats['faction_overrides']}, "
            f"birim_adı={stats['unit_name_overrides']}, "
            f"birim_açıklama={stats['unit_desc_overrides']}, "
            f"özellik={stats['feature_overrides']}, "
            f"komut={stats['command_overrides']}, "
            f"arayüz={stats['interface_overrides']}, "
            f"atlanan_eksik_anahtar={stats['skipped_missing_override_keys']}"
        )

    return 0, changed_files


def main() -> int:
    args = parse_args()
    repo_root: Path = args.repo_root.resolve()
    dry_run = args.dry_run or args.check

    if args.init_locale:
        return init_locale(repo_root, args.init_locale, args.native_name, dry_run)

    locales = [args.locale]
    if args.all_locales:
        locales = ["tr"]
        locales_dir = repo_root / "data" / "locales"
        if locales_dir.is_dir():
            for p in sorted(locales_dir.glob("*.json")):
                if p.stem != "tr":
                    locales.append(p.stem)

    any_changed = False
    for loc in locales:
        rc, changed = apply_for_locale(
            repo_root, loc, dry_run, args.stats, args.check
        )
        if rc != 0:
            return rc
        if changed:
            any_changed = True

    if args.check and any_changed:
        print(
            "HATA: Yerelleştirme çıktıları güncel değil! "
            "Lütfen 'python3 scripts/apply_localization.py' çalıştırın.",
            file=sys.stderr,
        )
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
