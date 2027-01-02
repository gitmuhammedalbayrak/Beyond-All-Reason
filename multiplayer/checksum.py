#!/usr/bin/env python3
"""BAR-TR-Steampunk deterministik SHA-256 senkronizasyon özeti aracı.

Standart kütüphane dışında bağımlılığı yoktur. Çok oyunculu maç öncesi
tüm oyuncuların aynı oyun verisi, arayüz ve çeviri dosyalarını kullandığını
doğrulamak için kullanılır.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import fnmatch
import hashlib
import json
from pathlib import Path
import sys
from typing import Iterable

PACKAGE_NAME = "bar-tr-steampunk"
PACKAGE_VERSION = "0.1.0-mvp"
ALGORITHM = "sha256"
SHORT_ID_LEN = 12
CHUNK_SIZE = 65536

FAST_ROOT_FILES = (
    "modinfo.lua",
    "init.lua",
    "modoptions.lua",
    "EngineOptions.lua",
)

FAST_DIRS = (
    "gamedata",
    "units",
    "weapons",
    "unitbasedefs",
    "luarules",
    "luaui",
    "language",
    "modules",
)

ALWAYS_IGNORED_DIR_NAMES = {".git", "__pycache__"}
ALWAYS_IGNORED_SUFFIXES = {".pyc", ".pyo"}


def default_repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def load_springignore(repo_root: Path) -> tuple[list[str], list[str]]:
    """springignore.txt dosyasını (kök-sabitli, genel) desen listelerine ayırır."""
    ignore_file = repo_root / "springignore.txt"
    anchored: list[str] = []
    unanchored: list[str] = []

    if not ignore_file.is_file():
        return anchored, unanchored

    for raw_line in ignore_file.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        line = line.replace("\\", "/")
        if line.startswith("/"):
            pattern = line.lstrip("/").rstrip("/")
            if pattern:
                anchored.append(pattern)
        else:
            pattern = line.rstrip("/")
            if pattern:
                unanchored.append(pattern)

    return anchored, unanchored


def is_ignored(rel_posix: str, anchored: list[str], unanchored: list[str]) -> bool:
    parts = rel_posix.split("/")
    if any(part in ALWAYS_IGNORED_DIR_NAMES for part in parts[:-1]):
        return True
    if parts[-1] in ALWAYS_IGNORED_DIR_NAMES:
        return True
    if Path(parts[-1]).suffix.lower() in ALWAYS_IGNORED_SUFFIXES:
        return True

    for pattern in anchored:
        if rel_posix == pattern or rel_posix.startswith(pattern + "/"):
            return True
        if fnmatch.fnmatchcase(rel_posix, pattern):
            return True

    for pattern in unanchored:
        if fnmatch.fnmatchcase(rel_posix, pattern):
            return True
        if any(fnmatch.fnmatchcase(part, pattern) for part in parts):
            return True

    return False


def collect_files(repo_root: Path, mode: str) -> list[Path]:
    """Deterministik biçimde sıralanmış göreli dosya yollarını toplar."""
    anchored, unanchored = load_springignore(repo_root)
    rel_paths: set[str] = set()

    if mode == "fast":
        for name in FAST_ROOT_FILES:
            candidate = repo_root / name
            if candidate.is_file() and not is_ignored(name, anchored, unanchored):
                rel_paths.add(name)

        for dirname in FAST_DIRS:
            target = repo_root / dirname
            if not target.is_dir():
                continue
            for file_path in target.rglob("*"):
                if not file_path.is_file():
                    continue
                rel_posix = file_path.relative_to(repo_root).as_posix()
                if not is_ignored(rel_posix, anchored, unanchored):
                    rel_paths.add(rel_posix)
    elif mode == "full":
        for file_path in repo_root.rglob("*"):
            if not file_path.is_file():
                continue
            rel_posix = file_path.relative_to(repo_root).as_posix()
            if not is_ignored(rel_posix, anchored, unanchored):
                rel_paths.add(rel_posix)
    else:
        raise ValueError(f"Desteklenmeyen mod: {mode}")

    return [repo_root / rel for rel in sorted(rel_paths)]


def hash_stream(hasher: "hashlib._Hash", path: Path) -> None:
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(CHUNK_SIZE)
            if not chunk:
                break
            hasher.update(chunk)


def compute_tree_checksum(repo_root: Path, mode: str = "fast") -> dict[str, object]:
    files = collect_files(repo_root, mode)
    hasher = hashlib.new(ALGORITHM)

    for file_path in files:
        rel_posix = file_path.relative_to(repo_root).as_posix()
        size = file_path.stat().st_size
        hasher.update(rel_posix.encode("utf-8"))
        hasher.update(b"\x00")
        hasher.update(str(size).encode("ascii"))
        hasher.update(b"\x00")
        hash_stream(hasher, file_path)
        hasher.update(b"\x00")

    digest = hasher.hexdigest()
    return build_manifest(digest=digest, file_count=len(files), mode=mode)


def compute_archive_checksum(archive_path: Path) -> dict[str, object]:
    if not archive_path.is_file():
        raise FileNotFoundError(f"Arşiv dosyası bulunamadı: {archive_path}")

    hasher = hashlib.new(ALGORITHM)
    hash_stream(hasher, archive_path)
    digest = hasher.hexdigest()
    return build_manifest(digest=digest, file_count=1, mode="archive")


def build_manifest(digest: str, file_count: int, mode: str) -> dict[str, object]:
    return {
        "package": PACKAGE_NAME,
        "version": PACKAGE_VERSION,
        "algorithm": ALGORITHM,
        "short_id": digest[:SHORT_ID_LEN],
        "digest": digest,
        "file_count": file_count,
        "mode": mode,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }


def matches_expected(digest: str, short_id: str, expected: str) -> bool:
    norm = expected.strip().lower()
    if not norm:
        return False
    if len(norm) == len(digest):
        return digest.lower() == norm
    if len(norm) == len(short_id):
        return short_id.lower() == norm
    return digest.lower().startswith(norm)


def load_manifest(manifest_path: Path) -> dict[str, object]:
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Checksum manifesti bulunamadı: {manifest_path}")
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Geçersiz checksum manifesti: JSON nesnesi bekleniyor.")
    for key in ("package", "version", "algorithm", "short_id", "digest", "file_count"):
        if key not in data:
            raise ValueError(f"Checksum manifestinde eksik alan: {key}")
    return data


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="BAR-TR-Steampunk deterministik SHA-256 senkronizasyon özeti aracı",
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_repo_root(),
        help="BAR.sdd depo kök dizini (varsayılan: betiğin üst dizini).",
    )
    mode_group = parser.add_mutually_exclusive_group()
    mode_group.add_argument(
        "--full",
        action="store_true",
        help="springignore.txt dışındaki tüm depo dosyalarını özetle.",
    )
    mode_group.add_argument(
        "--archive",
        type=Path,
        default=None,
        help="Verilen .sdz arşivinin tam SHA-256 özetini hesapla.",
    )
    parser.add_argument(
        "--generate",
        nargs="?",
        const="__DEFAULT__",
        default=None,
        metavar="MANIFEST_PATH",
        help="Checksum manifestini üret (varsayılan: multiplayer/checksum.json).",
    )
    parser.add_argument(
        "--verify",
        nargs="?",
        const="__DEFAULT__",
        default=None,
        metavar="MANIFEST_PATH",
        help="Checksum manifestini yeniden hesaplayıp doğrula.",
    )
    parser.add_argument(
        "--expected",
        type=str,
        default=None,
        help="Sunucu/ev sahibinin beklediği tam SHA-256 veya kısa özet (short_id).",
    )
    parser.add_argument(
        "--print-short",
        action="store_true",
        help="Sadece 12 karakterlik kısa özeti (short_id) yazdır.",
    )
    return parser


def resolve_manifest_path(repo_root: Path, raw_value: str) -> Path:
    if raw_value == "__DEFAULT__":
        return repo_root / "multiplayer" / "checksum.json"
    return Path(raw_value).expanduser()


def compute_for_args(args: argparse.Namespace, repo_root: Path, mode_override: str | None = None) -> dict[str, object]:
    if args.archive is not None:
        return compute_archive_checksum(args.archive.expanduser().resolve())
    mode = mode_override or ("full" if args.full else "fast")
    return compute_tree_checksum(repo_root, mode=mode)


def resolve_game_root(base_root: Path) -> Path:
    if (base_root / "modinfo.lua").is_file():
        return base_root
    installed_sdd = base_root / "games" / "bar-tr-steampunk.sdd"
    if (installed_sdd / "modinfo.lua").is_file():
        return installed_sdd.resolve()
    return base_root


def main(argv: Iterable[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(list(argv) if argv is not None else None)
    repo_root = args.repo_root.expanduser().resolve()
    game_root = resolve_game_root(repo_root)

    if args.generate is not None:
        manifest_path = resolve_manifest_path(repo_root, args.generate)
        try:
            manifest = compute_for_args(args, game_root)
        except Exception as exc:
            print(f"[HATA] Checksum hesaplanamadı: {exc}", file=sys.stderr)
            return 1

        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        manifest_path.write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        if args.print_short:
            print(manifest["short_id"])
        else:
            print(
                f"[TAMAM] Checksum üretildi: {manifest_path} "
                f"(short_id={manifest['short_id']}, dosyalar={manifest['file_count']}, mod={manifest['mode']})"
            )
        return 0

    manifest_data: dict[str, object] | None = None
    mode_override: str | None = None

    if args.verify is not None:
        manifest_path = resolve_manifest_path(repo_root, args.verify)
        try:
            manifest_data = load_manifest(manifest_path)
        except Exception as exc:
            print(f"[HATA] {exc}", file=sys.stderr)
            return 1
        if not args.full and args.archive is None:
            manifest_mode = str(manifest_data.get("mode", "fast"))
            if manifest_mode in ("fast", "full"):
                mode_override = manifest_mode

    try:
        current = compute_for_args(args, game_root, mode_override=mode_override)
    except Exception as exc:
        print(f"[HATA] Checksum hesaplanamadı: {exc}", file=sys.stderr)
        return 1

    current_digest = str(current["digest"])
    current_short = str(current["short_id"])

    if manifest_data is not None:
        expected_digest = str(manifest_data["digest"]).lower()
        expected_short = str(manifest_data["short_id"]).lower()
        if current_digest.lower() != expected_digest or current_short.lower() != expected_short:
            print(
                "[UYARI] Checksum UYUŞMAZLIĞI! Yerel dosyalar manifest ile eşleşmiyor.\n"
                f"  Manifest short_id : {expected_short}\n"
                f"  Yerel    short_id : {current_short}\n"
                f"  Manifest SHA-256  : {expected_digest}\n"
                f"  Yerel    SHA-256  : {current_digest}\n"
                "Çözüm: Aynı BAR-TR-Steampunk sürümünü yükleyin veya geliştiriciyseniz "
                "`python3 multiplayer/checksum.py --generate` çalıştırın.",
                file=sys.stderr,
            )
            return 1

    if args.expected is not None:
        if not matches_expected(current_digest, current_short, args.expected):
            print(
                "[UYARI] Sunucu checksum UYUŞMAZLIĞI! Maç senkronizasyon hatası (desync) riski.\n"
                f"  Beklenen : {args.expected}\n"
                f"  Yerel    : {current_short} ({current_digest})\n"
                "Çözüm: Ev sahibi ile birebir aynı paket sürümünü ve oyun dosyalarını kullanın.",
                file=sys.stderr,
            )
            return 1

    if args.print_short:
        print(current_short)
    elif args.verify is not None or args.expected is not None:
        print(
            f"[TAMAM] Checksum doğrulandı: short_id={current_short} "
            f"(dosyalar={current['file_count']}, mod={current['mode']})"
        )
    else:
        print(json.dumps(current, indent=2, ensure_ascii=False))

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
