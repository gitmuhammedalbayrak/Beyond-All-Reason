#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# If launched interactively with no arguments (e.g., via a cached desktop shortcut),
# open the Singleplayer menu so the user is never dropped into a headless server.
if [[ $# -eq 0 && -t 0 ]]; then
  for solo_cand in "${SCRIPT_DIR}/bar-tr-steampunk-solo" "${SCRIPT_DIR}/play_solo.sh"; do
    if [[ -f "$solo_cand" ]]; then
      exec bash "$solo_cand"
    fi
  done
fi
TEMPLATE_PATH="${REPO_ROOT}/multiplayer/startscript.template.txt"
CHECKSUM_SCRIPT="${REPO_ROOT}/multiplayer/checksum.py"
CHECKSUM_MANIFEST="${REPO_ROOT}/multiplayer/checksum.json"

MODE="host"
PLAYER="Komutan"
FACTION="turkler"
MAP_NAME="Comet Catcher Redux"
HOST_IP=""
PORT="8452"
AI_NAME="none"
EXPECTED_CHECKSUM=""
ENGINE_DIR=""
OUTPUT_PATH="${REPO_ROOT}/dist/startscript.txt"
DRY_RUN=0
SKIP_CHECKSUM=0

usage() {
  cat <<'EOF'
Kullanım: scripts/host_match.sh [SEÇENEKLER]

BAR-TR-Steampunk (0.1.0-mvp) LAN / Doğrudan IP maç başlatma betiği.

Seçenekler:
  --mode host|join              Çalışma modu (varsayılan: host)
  --player AD                   Oyuncu adı (varsayılan: Komutan)
  --faction turkler|siyonistler Fraksiyon seçimi (varsayılan: turkler)
  --map HARITA                  Harita adı (varsayılan: Comet Catcher Redux)
  --host-ip IP                  Ev sahibi IP (host: 0.0.0.0, join: 127.0.0.1)
  --port PORT                   UDP portu (varsayılan: 8452)
  --ai BARb|SimpleDefenderAI|NullAI|none
                                Rakip yapay zeka (varsayılan: none)
  --expected-checksum HASH      Ev sahibinin beklenen SHA-256 / short_id değeri
  --engine-dir DIZIN            spring-dedicated / spring ikililerinin dizini
  --output DOSYA                Üretilecek startscript yolu (varsayılan: dist/startscript.txt)
  --dry-run                     Motoru başlatmadan doğrula ve startscript üret
  --skip-checksum               Checksum doğrulamasını atla (yalnızca hata ayıklama)
  -h, --help                    Bu yardım iletisini göster
EOF
}

die() {
  echo "[HATA] $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      [[ $# -ge 2 ]] || die "--mode değeri eksik."
      MODE="$2"
      shift 2
      ;;
    --player)
      [[ $# -ge 2 ]] || die "--player değeri eksik."
      PLAYER="$2"
      shift 2
      ;;
    --faction)
      [[ $# -ge 2 ]] || die "--faction değeri eksik."
      FACTION="${2,,}"
      shift 2
      ;;
    --map)
      [[ $# -ge 2 ]] || die "--map değeri eksik."
      MAP_NAME="$2"
      shift 2
      ;;
    --host-ip)
      [[ $# -ge 2 ]] || die "--host-ip değeri eksik."
      HOST_IP="$2"
      shift 2
      ;;
    --port)
      [[ $# -ge 2 ]] || die "--port değeri eksik."
      PORT="$2"
      shift 2
      ;;
    --ai)
      [[ $# -ge 2 ]] || die "--ai değeri eksik."
      AI_NAME="$2"
      shift 2
      ;;
    --expected-checksum)
      [[ $# -ge 2 ]] || die "--expected-checksum değeri eksik."
      EXPECTED_CHECKSUM="$2"
      shift 2
      ;;
    --engine-dir)
      [[ $# -ge 2 ]] || die "--engine-dir değeri eksik."
      ENGINE_DIR="$2"
      shift 2
      ;;
    --output)
      [[ $# -ge 2 ]] || die "--output değeri eksik."
      OUTPUT_PATH="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --skip-checksum)
      SKIP_CHECKSUM=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Bilinmeyen seçenek: $1 (yardım için --help)"
      ;;
  esac
done

case "$MODE" in
  host)
    IS_HOST=1
    [[ -n "$HOST_IP" ]] || HOST_IP="0.0.0.0"
    ;;
  join)
    IS_HOST=0
    [[ -n "$HOST_IP" ]] || HOST_IP="127.0.0.1"
    ;;
  *)
    die "Geçersiz --mode değeri: '${MODE}'. Geçerli değerler: host, join"
    ;;
esac

case "$FACTION" in
  turkler)
    PLAYER_SIDE="Armada"
    OPPONENT_SIDE="Cortex"
    FACTION_LABEL="Türkler (Armada)"
    ;;
  siyonistler)
    PLAYER_SIDE="Cortex"
    OPPONENT_SIDE="Armada"
    FACTION_LABEL="Siyonistler (Cortex)"
    ;;
  *)
    die "Geçersiz --faction değeri: '${FACTION}'. Geçerli değerler: turkler, siyonistler"
    ;;
esac

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  die "Geçersiz UDP portu: '${PORT}' (1-65535 arası olmalı)."
fi

case "$AI_NAME" in
  BARb|SimpleDefenderAI|NullAI|none)
    ;;
  *)
    die "Geçersiz --ai değeri: '${AI_NAME}'. Geçerli değerler: BARb, SimpleDefenderAI, NullAI, none"
    ;;
esac

[[ -f "$TEMPLATE_PATH" ]] || die "Startscript şablonu bulunamadı: ${TEMPLATE_PATH}"
command -v python3 >/dev/null 2>&1 || die "python3 bulunamadı. Lütfen Python 3 yükleyin."

CHECKSUM_SHORT="skipped"
CHECKSUM_DIGEST="skipped"

if (( SKIP_CHECKSUM == 0 )); then
  [[ -f "$CHECKSUM_SCRIPT" ]] || die "Checksum betiği bulunamadı: ${CHECKSUM_SCRIPT}"
  [[ -f "$CHECKSUM_MANIFEST" ]] || die "Checksum manifesti bulunamadı: ${CHECKSUM_MANIFEST}. Önce 'python3 multiplayer/checksum.py --generate' çalıştırın."

  verify_args=("$CHECKSUM_SCRIPT" "--repo-root" "$REPO_ROOT" "--verify" "$CHECKSUM_MANIFEST")
  if [[ -n "$EXPECTED_CHECKSUM" ]]; then
    verify_args+=("--expected" "$EXPECTED_CHECKSUM")
  fi

  if ! python3 "${verify_args[@]}"; then
    die "Checksum doğrulaması başarısız! Maç başlatma iptal edildi."
  fi

  read -r CHECKSUM_SHORT CHECKSUM_DIGEST < <(
    python3 -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); print(d["short_id"], d["digest"])' "$CHECKSUM_MANIFEST"
  )
else
  echo "[UYARI] --skip-checksum etkin; senkronizasyon doğrulaması atlandı!" >&2
  if [[ -f "$CHECKSUM_MANIFEST" ]]; then
    read -r CHECKSUM_SHORT CHECKSUM_DIGEST < <(
      python3 -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); print(d["short_id"], d["digest"])' "$CHECKSUM_MANIFEST"
    )
  fi
fi

mkdir -p "$(dirname "$OUTPUT_PATH")"

python3 - "$TEMPLATE_PATH" "$OUTPUT_PATH" \
  "$MAP_NAME" "$HOST_IP" "$PORT" "$IS_HOST" "$PLAYER" \
  "$PLAYER_SIDE" "$OPPONENT_SIDE" "$CHECKSUM_SHORT" "$CHECKSUM_DIGEST" "$AI_NAME" <<'PYEOF'
from pathlib import Path
import sys

(
    template_path,
    output_path,
    map_name,
    host_ip,
    host_port,
    is_host,
    player_name,
    player_side,
    opponent_side,
    checksum_short,
    checksum_digest,
    ai_name,
) = sys.argv[1:]

if ai_name == "none":
    ai_block = ""
else:
    ai_block = (
        "\t[ai1]\n"
        "\t{\n"
        "\t\tHost=0;\n"
        "\t\tIsFromDemo=0;\n"
        f"\t\tName={ai_name}(1);\n"
        f"\t\tShortName={ai_name};\n"
        "\t\tTeam=1;\n"
        "\t\tVersion=<not-versioned>;\n"
        "\t}\n"
    )

replacements = {
    "__MAP_NAME__": map_name,
    "__HOST_IP__": host_ip,
    "__HOST_PORT__": host_port,
    "__IS_HOST__": is_host,
    "__PLAYER_NAME__": player_name,
    "__PLAYER_SIDE__": player_side,
    "__OPPONENT_SIDE__": opponent_side,
    "__CHECKSUM_SHORT__": checksum_short,
    "__CHECKSUM_DIGEST__": checksum_digest,
    "__AI_BLOCK__": ai_block,
}

content = Path(template_path).read_text(encoding="utf-8")
for key, value in replacements.items():
    content = content.replace(key, value)

Path(output_path).write_text(content, encoding="utf-8", newline="\n")
PYEOF

find_engine() {
  local candidates=()
  if [[ "$MODE" == "host" && "$AI_NAME" == "none" ]]; then
    candidates=("spring-dedicated" "spring")
  else
    candidates=("spring" "spring-dedicated")
  fi

  if [[ -n "$ENGINE_DIR" ]]; then
    for bin in "${candidates[@]}"; do
      if [[ -x "${ENGINE_DIR}/${bin}" ]]; then
        printf '%s\n' "${ENGINE_DIR}/${bin}"
        return 0
      fi
    done
    return 1
  fi

  for bin in "${candidates[@]}"; do
    if command -v "$bin" >/dev/null 2>&1; then
      command -v "$bin"
      return 0
    fi
  done

  local matches=()
  shopt -s nullglob
  for bin in "${candidates[@]}"; do
    matches=(
      "${HOME}/.var/app/info.beyondallreason.bar/data/engine/"*"/${bin}"
      "${HOME}/.local/state/Beyond All Reason/engine/"*"/${bin}"
    )
    if [[ ${#matches[@]} -gt 0 ]]; then
      local found="${matches[${#matches[@]}-1]}"
      if [[ -x "$found" ]]; then
        shopt -u nullglob
        printf '%s\n' "$found"
        return 0
      fi
    fi
  done
  shopt -u nullglob
  return 1
}

ENGINE_BIN=""
if found="$(find_engine)"; then
  ENGINE_BIN="$found"
fi

DISPLAY_CMD="${ENGINE_BIN:-spring-dedicated} \"${OUTPUT_PATH}\""
if [[ "$MODE" != "host" || "$AI_NAME" != "none" ]]; then
  DISPLAY_CMD="${ENGINE_BIN:-spring} \"${OUTPUT_PATH}\""
fi

echo "=== BAR-TR-Steampunk Maç Yapılandırması ==="
echo "  Mod            : ${MODE} (IsHost=${IS_HOST})"
echo "  Oyuncu         : ${PLAYER}"
echo "  Fraksiyon      : ${FACTION_LABEL} | Rakip: ${OPPONENT_SIDE}"
echo "  Harita         : ${MAP_NAME}"
echo "  Adres / Port   : ${HOST_IP}:${PORT} (UDP)"
echo "  AI             : ${AI_NAME}"
echo "  Checksum       : ${CHECKSUM_SHORT}"
echo "  Startscript    : ${OUTPUT_PATH}"
echo "  Motor komutu   : ${DISPLAY_CMD}"

if (( DRY_RUN == 1 )); then
  echo "[DRY-RUN] Motor başlatılmadı. Startscript başarıyla üretildi."
  exit 0
fi

if [[ -z "$ENGINE_BIN" ]]; then
  cat >&2 <<EOF
[HATA] Recoil / Spring motor ikilisi (spring-dedicated veya spring) bulunamadı!
Çözüm önerileri:
  1. Beyond All Reason / Recoil motorunu kurun: https://www.beyondallreason.info/download
  2. Motor dizinini açıkça verin: --engine-dir /tam/yol/recoil
  3. Veya motor olmadan yalnızca startscript üretmek için --dry-run ekleyin.
EOF
  exit 1
fi

ENGINE_ARGS=("$OUTPUT_PATH")
if [[ -d "${REPO_ROOT}/games" ]]; then
  ENGINE_ARGS=(--isolation --write-dir "$REPO_ROOT" "$OUTPUT_PATH")
fi

echo "[BAŞLATILIYOR] ${ENGINE_BIN} ${ENGINE_ARGS[*]}"
exec "$ENGINE_BIN" "${ENGINE_ARGS[@]}"
