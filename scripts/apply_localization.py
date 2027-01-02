#!/usr/bin/env python3
"""Apply BAR-TR-Steampunk localization rules and overrides to language/tr/*.json.

Stdlib-only, idempotent. Preserves existing Turkish translations, backfills any
missing keys from language/en/*.json, applies terminology rules with placeholder
and URL protection, and applies curated faction, unit, and interface overrides
from data/names_map.json.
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
        description="Apply data/names_map.json localization to language/tr/*.json"
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_root,
        help="Path to BAR.sdd repository root",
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


def merge_backfill_and_transform(
    en_node: Any,
    tr_node: Any,
    has_tr: bool,
    compiled_rules: list[tuple[re.Pattern[str], str]],
    stats: dict[str, int],
) -> Any:
    if isinstance(en_node, dict):
        result: dict[str, Any] = {}
        tr_dict = tr_node if has_tr and isinstance(tr_node, dict) else {}
        for key, en_val in en_node.items():
            if key in tr_dict:
                result[key] = merge_backfill_and_transform(
                    en_val, tr_dict[key], True, compiled_rules, stats
                )
            else:
                stats["backfilled"] += count_leaves(en_val)
                result[key] = merge_backfill_and_transform(
                    en_val, en_val, False, compiled_rules, stats
                )
        # Preserve any extra keys present only in TR
        if has_tr and isinstance(tr_node, dict):
            for key, tr_val in tr_node.items():
                if key not in result:
                    result[key] = copy.deepcopy(tr_val)
        return result

    if isinstance(en_node, list):
        if has_tr and isinstance(tr_node, list) and len(tr_node) == len(en_node):
            return [
                merge_backfill_and_transform(ev, tv, True, compiled_rules, stats)
                for ev, tv in zip(en_node, tr_node)
            ]
        return [
            merge_backfill_and_transform(ev, ev, False, compiled_rules, stats)
            for ev in en_node
        ]

    value = tr_node if has_tr and type(tr_node) is type(en_node) else en_node
    if has_tr and type(tr_node) is not type(en_node):
        stats["type_fixed"] += 1
    if isinstance(value, str):
        stats["strings_scanned"] += 1
        new_value, count = apply_rules_protected(value, compiled_rules)
        if count > 0 and new_value != value:
            stats["rule_replacements"] += count
        return new_value
    return value


def count_leaves(node: Any) -> int:
    if isinstance(node, dict):
        return sum(count_leaves(v) for v in node.values())
    if isinstance(node, list):
        return sum(count_leaves(v) for v in node)
    return 1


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
    en_data: dict[str, Any],
    tr_data: dict[str, Any],
    names_map: dict[str, Any],
    stats: dict[str, int],
) -> None:
    if filename == "units.json":
        factions = names_map.get("factions", {})
        for code, info in factions.items():
            tr_label = info.get("tr")
            if tr_label and has_dotted_key(en_data, f"units.factions.{code}"):
                if set_dotted_key(tr_data, f"units.factions.{code}", tr_label):
                    stats["faction_overrides"] += 1

        units_map = names_map.get("units", {})
        for unit_id, info in units_map.items():
            tr_name = info.get("tr_name")
            tr_desc = info.get("tr_desc")
            if tr_name and has_dotted_key(en_data, f"units.names.{unit_id}"):
                if set_dotted_key(tr_data, f"units.names.{unit_id}", tr_name):
                    stats["unit_name_overrides"] += 1
            if tr_desc and has_dotted_key(en_data, f"units.descriptions.{unit_id}"):
                if set_dotted_key(tr_data, f"units.descriptions.{unit_id}", tr_desc):
                    stats["unit_desc_overrides"] += 1

    elif filename == "interface.json":
        iface_overrides = names_map.get("interface_overrides", {})
        for dotted_key, value in iface_overrides.items():
            if has_dotted_key(en_data, dotted_key):
                if set_dotted_key(tr_data, dotted_key, value):
                    stats["interface_overrides"] += 1
            else:
                stats["skipped_missing_override_keys"] += 1


def main() -> int:
    args = parse_args()
    repo_root: Path = args.repo_root.resolve()
    en_dir = repo_root / "language" / "en"
    tr_dir = repo_root / "language" / "tr"
    names_map_path = repo_root / "data" / "names_map.json"

    if not en_dir.is_dir():
        print(f"HATA: Bulunamadı: {en_dir}", file=sys.stderr)
        return 1
    if not names_map_path.is_file():
        print(f"HATA: Bulunamadı: {names_map_path}", file=sys.stderr)
        return 1

    tr_dir.mkdir(parents=True, exist_ok=True)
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
        "skipped_missing_override_keys": 0,
    }

    changed_files: list[str] = []
    dry_run = args.dry_run or args.check

    for en_path in sorted(en_dir.glob("*.json")):
        stats["files_total"] += 1
        filename = en_path.name
        tr_path = tr_dir / filename

        en_data = load_json(en_path)
        if tr_path.is_file():
            orig_text = tr_path.read_text(encoding="utf-8")
            tr_data = json.loads(orig_text)
            has_tr = True
        else:
            orig_text = ""
            tr_data = {}
            has_tr = False

        merged = merge_backfill_and_transform(
            en_data, tr_data, has_tr, compiled_rules, stats
        )
        apply_overrides(filename, en_data, merged, names_map, stats)
        new_text = dump_json_text(merged)

        if new_text != orig_text:
            stats["files_changed"] += 1
            changed_files.append(filename)
            if not dry_run:
                tr_path.write_text(new_text, encoding="utf-8")

    if args.stats or args.check or dry_run:
        mode = "KONTROL" if args.check else ("DENEME" if dry_run else "UYGULANDI")
        print(f"[apply_localization] Mod: {mode}")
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
            f"arayüz={stats['interface_overrides']}, "
            f"atlanan_eksik_anahtar={stats['skipped_missing_override_keys']}"
        )

    if args.check and changed_files:
        print(
            "HATA: Yerelleştirme çıktıları güncel değil! "
            "Lütfen 'python3 scripts/apply_localization.py' çalıştırın.",
            file=sys.stderr,
        )
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
