#!/usr/bin/env bash
# BAR-TR-Steampunk çevrimdışı Tek Oyunculu (Yapay Zekâya Karşı) başlatıcısı
# License: GPL-2.0-or-later

set -euo pipefail

on_error() {
	local code=$?
	if [[ -t 0 && "${DRY_RUN:-0}" -eq 0 ]]; then
		echo "" >&2
		echo "[HATA] İşlem çıkış kodu ${code} ile sonlandı." >&2
		read -r -p "Kapatmak için Enter'a basın..." _ || true
	fi
	exit "${code}"
}
trap on_error ERR

APP_NAME="BAR-TR-Steampunk"
PKG_SLUG="bar-tr-steampunk"
GAME_TYPE="BAR-TR-Steampunk 0.1.0-mvp"
DEFAULT_DATA_DIR="${HOME}/.local/state/${PKG_SLUG}"

DATA_DIR="${DEFAULT_DATA_DIR}"
PLAYER_NAME="Komutan"
FACTION=""
AI_NAME=""
MAP_NAME=""
ENGINE_BIN=""
NON_INTERACTIVE=0
DRY_RUN=0

usage() {
	cat <<'EOF'
Kullanım: play_solo.sh [SEÇENEKLER]

Seçenekler:
  --player <ad>          Oyuncu adı (varsayılan: Komutan)
  --faction <taraf>      turkler | siyonistler
  --ai <yz>              SimpleDefenderAI | SimpleAI | BARb | NullAI
  --map <harita>         Harita adı (ör. "Red Comet Remake 1.8")
  --data-dir <dizin>     Veri dizini (varsayılan: ~/.local/state/bar-tr-steampunk)
  --engine <yol>         Recoil/Spring çalıştırılabilir dosya yolu
  --non-interactive      Menü sormadan varsayılan/verilen değerlerle başlat
  --dry-run              Oyunu başlatmadan startscript_solo.txt üret ve göster
  -h, --help             Bu yardım mesajını göster
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--player)
			[[ $# -ge 2 ]] || { echo "HATA: --player için ad gerekli." >&2; exit 1; }
			PLAYER_NAME="$2"
			shift 2
			;;
		--faction)
			[[ $# -ge 2 ]] || { echo "HATA: --faction için değer gerekli." >&2; exit 1; }
			FACTION="${2,,}"
			shift 2
			;;
		--ai)
			[[ $# -ge 2 ]] || { echo "HATA: --ai için değer gerekli." >&2; exit 1; }
			AI_NAME="$2"
			shift 2
			;;
		--map)
			[[ $# -ge 2 ]] || { echo "HATA: --map için değer gerekli." >&2; exit 1; }
			MAP_NAME="$2"
			shift 2
			;;
		--data-dir)
			[[ $# -ge 2 ]] || { echo "HATA: --data-dir için dizin gerekli." >&2; exit 1; }
			DATA_DIR="$2"
			shift 2
			;;
		--engine)
			[[ $# -ge 2 ]] || { echo "HATA: --engine için dosya yolu gerekli." >&2; exit 1; }
			ENGINE_BIN="$2"
			shift 2
			;;
		--non-interactive)
			NON_INTERACTIVE=1
			shift
			;;
		--dry-run)
			DRY_RUN=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "HATA: Bilinmeyen seçenek: $1" >&2
			usage >&2
			exit 1
			;;
	esac
done

find_engine() {
	if [[ -n "${ENGINE_BIN}" ]]; then
		printf '%s\n' "${ENGINE_BIN}"
		return 0
	fi
	local candidate=""
	for bin in spring recoil; do
		if command -v "${bin}" >/dev/null 2>&1; then
			command -v "${bin}"
			return 0
		fi
	done

	shopt -s nullglob
	local matches=(
		"${HOME}/.var/app/info.beyondallreason.bar/data/engine/"*"/spring"
		"${HOME}/.local/state/Beyond All Reason/engine/"*"/spring"
	)
	shopt -u nullglob
	if [[ ${#matches[@]} -gt 0 ]]; then
		candidate="${matches[${#matches[@]}-1]}"
		if [[ -x "${candidate}" ]]; then
			printf '%s\n' "${candidate}"
			return 0
		fi
	fi
	return 1
}

link_maps_if_needed() {
	local maps_dir="${DATA_DIR}/maps"
	if [[ -e "${maps_dir}" ]]; then
		return 0
	fi
	local src=""
	for cand in \
		"${HOME}/.var/app/info.beyondallreason.bar/data/maps" \
		"${HOME}/.local/state/Beyond All Reason/maps"; do
		if [[ -d "${cand}" ]]; then
			src="${cand}"
			break
		fi
	done
	if [[ -n "${src}" && "${DRY_RUN}" -eq 0 ]]; then
		mkdir -p "${DATA_DIR}"
		ln -sfn "${src}" "${maps_dir}"
		echo "[OK] Harita dizini bağlandı: ${maps_dir} -> ${src}"
	fi
}

ensure_locale_settings() {
	local cfg_path="${DATA_DIR}/springsettings.cfg"
	python3 - "${cfg_path}" <<'PYEOF'
import os
import re
import sys

cfg_path = sys.argv[1]
os.makedirs(os.path.dirname(cfg_path), exist_ok=True)
lines = []
if os.path.exists(cfg_path):
    with open(cfg_path, "r", encoding="utf-8", errors="replace") as fh:
        lines = fh.readlines()

defaults = {
    "language": "tr",
    "language_english_unit_names": "0",
}
found = set()
out_lines = []
for line in lines:
    matched = False
    for key, val in defaults.items():
        if re.match(rf"^\s*{re.escape(key)}\s*=", line, re.IGNORECASE):
            matched = True
            if key not in found:
                out_lines.append(f"{key} = {val}\n")
                found.add(key)
            break
    if not matched:
        out_lines.append(line)

for key, val in defaults.items():
    if key not in found:
        if out_lines and not out_lines[-1].endswith("\n"):
            out_lines[-1] += "\n"
        out_lines.append(f"{key} = {val}\n")

with open(cfg_path, "w", encoding="utf-8") as fh:
    fh.writelines(out_lines)
PYEOF
}

list_map_options() {
	local maps_dir="${DATA_DIR}/maps"
	if [[ ! -d "${maps_dir}" ]]; then
		return 0
	fi
	python3 - "${maps_dir}" <<'PYEOF'
from pathlib import Path
import re
import shutil
import subprocess
import sys

maps_dir = Path(sys.argv[1])
has_7z = shutil.which("7z") is not None
files = sorted(
    p for p in maps_dir.iterdir()
    if p.is_file() and p.suffix.lower() in (".sd7", ".sdz")
)
for p in files[:20]:
    label = ""
    if has_7z:
        try:
            proc = subprocess.run(
                ["7z", "e", "-so", str(p), "mapinfo.lua"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                check=False,
                timeout=2,
            )
            txt = proc.stdout.decode("utf-8", errors="ignore")
            m_name = re.search(r'\bname\s*=\s*"([^"]+)"', txt)
            m_ver = re.search(r'\bversion\s*=\s*"([^"]+)"', txt)
            if m_name:
                name = m_name.group(1).strip()
                ver = m_ver.group(1).strip() if m_ver else ""
                if ver and not name.endswith(ver):
                    label = f"{name} {ver}"
                else:
                    label = name
        except Exception:
            label = ""
    print(label or p.stem.replace("_", " "))
PYEOF
}

choose_interactive() {
	echo "=========================================="
	echo "  ${APP_NAME} — Tek Oyunculu"
	echo "=========================================="

	if [[ -z "${FACTION}" ]]; then
		echo ""
		echo "Tarafını seç:"
		echo "  1) Türkler (Bakır / Turkuaz — taktiksel incelik)"
		echo "  2) Siyonistler (Pirinç / Altın — ağır ateş gücü)"
		read -r -p "Seçim [1]: " choice || choice="1"
		case "${choice}" in
			2) FACTION="siyonistler" ;;
			*) FACTION="turkler" ;;
		esac
	fi

	if [[ -z "${AI_NAME}" ]]; then
		echo ""
		echo "Yapay zekâ zorluğu:"
		echo "  1) Kolay (SimpleDefenderAI)"
		echo "  2) Orta (SimpleAI)"
		echo "  3) Zor (BARb)"
		echo "  4) Eğitim / Pasif (NullAI)"
		read -r -p "Seçim [1]: " choice || choice="1"
		case "${choice}" in
			2) AI_NAME="SimpleAI" ;;
			3) AI_NAME="BARb" ;;
			4) AI_NAME="NullAI" ;;
			*) AI_NAME="SimpleDefenderAI" ;;
		esac
	fi

	if [[ -z "${MAP_NAME}" ]]; then
		echo ""
		echo "Harita seç (varsayılan: Red Comet Remake 1.8):"
		local maps=()
		while IFS= read -r line; do
			[[ -n "${line}" ]] && maps+=("${line}")
		done < <(list_map_options)
		if [[ ${#maps[@]} -gt 0 ]]; then
			local idx=1
			for m in "${maps[@]}"; do
				printf "  %2d) %s\n" "${idx}" "${m}"
				idx=$((idx + 1))
			done
			read -r -p "Harita numarası veya adı [Red Comet Remake 1.8]: " choice || choice=""
			if [[ -z "${choice}" ]]; then
				MAP_NAME="Red Comet Remake 1.8"
			elif [[ "${choice}" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#maps[@]} )); then
				MAP_NAME="${maps[$((choice - 1))]}"
			else
				MAP_NAME="${choice}"
			fi
		else
			read -r -p "Harita adı [Red Comet Remake 1.8]: " choice || choice=""
			MAP_NAME="${choice:-Red Comet Remake 1.8}"
		fi
	fi
}

link_maps_if_needed

if [[ "${NON_INTERACTIVE}" -eq 0 && -t 0 && ( -z "${FACTION}" || -z "${AI_NAME}" || -z "${MAP_NAME}" ) ]]; then
	choose_interactive
fi

FACTION="${FACTION:-turkler}"
AI_NAME="${AI_NAME:-SimpleDefenderAI}"
MAP_NAME="${MAP_NAME:-Red Comet Remake 1.8}"

case "${FACTION}" in
	turkler|türkler|arm|armada)
		PLAYER_SIDE="Armada"
		PLAYER_LABEL="Türkler"
		OPPONENT_SIDE="Cortex"
		OPPONENT_LABEL="Siyonistler"
		;;
	siyonistler|cor|cortex)
		PLAYER_SIDE="Cortex"
		PLAYER_LABEL="Siyonistler"
		OPPONENT_SIDE="Armada"
		OPPONENT_LABEL="Türkler"
		;;
	*)
		echo "HATA: Geçersiz fraksiyon: '${FACTION}' (turkler | siyonistler kullanın)" >&2
		exit 1
		;;
esac

if ! RESOLVED_ENGINE="$(find_engine)"; then
	RESOLVED_ENGINE="spring"
fi

STARTSCRIPT="${DATA_DIR}/startscript_solo.txt"
SCRIPT_CONTENT="$(cat <<EOF
[Game]
{
	GameType=${GAME_TYPE};
	Mapname=${MAP_NAME};
	HostIP=127.0.0.1;
	HostPort=8452;
	IsHost=1;
	MyPlayerName=${PLAYER_NAME};
	StartPosType=2;

	[modoptions]
	{
		language=tr;
	}

	[allyTeam0]
	{
		numallies=0;
		startrectleft=0;
		startrecttop=0;
		startrectright=0.2;
		startrectbottom=1;
	}

	[allyTeam1]
	{
		numallies=0;
		startrectleft=0.8;
		startrecttop=0;
		startrectright=1;
		startrectbottom=1;
	}

	[player0]
	{
		Name=${PLAYER_NAME};
		Team=0;
		Spectator=0;
		CountryCode=TR;
	}

	[team0]
	{
		TeamLeader=0;
		AllyTeam=0;
		Side=${PLAYER_SIDE};
		Handicap=0;
		RgbColor=0.722 0.451 0.200;
	}

	[team1]
	{
		TeamLeader=0;
		AllyTeam=1;
		Side=${OPPONENT_SIDE};
		Handicap=0;
		RgbColor=0.773 0.627 0.349;
	}

	[ai1]
	{
		Host=0;
		IsFromDemo=0;
		Name=${AI_NAME}(1);
		ShortName=${AI_NAME};
		Team=1;
		Version=<not-versioned>;
	}
}
EOF
)"

echo "=== ${APP_NAME} Tek Oyunculu Yapılandırması ==="
echo "  Oyuncu      : ${PLAYER_NAME}"
echo "  Taraf       : ${PLAYER_LABEL} (${PLAYER_SIDE}) | Rakip (YZ): ${OPPONENT_LABEL} (${OPPONENT_SIDE})"
echo "  Yapay Zekâ  : ${AI_NAME}"
echo "  Harita      : ${MAP_NAME}"
echo "  Veri dizini : ${DATA_DIR}"
echo "  Motor       : ${RESOLVED_ENGINE}"
echo "  Startscript : ${STARTSCRIPT}"

if [[ "${DRY_RUN}" -eq 1 ]]; then
	echo "[DRY-RUN] Komut: \"${RESOLVED_ENGINE}\" --isolation --write-dir \"${DATA_DIR}\" \"${STARTSCRIPT}\""
	exit 0
fi

if [[ ! -x "${RESOLVED_ENGINE}" ]] && ! command -v "${RESOLVED_ENGINE}" >/dev/null 2>&1; then
	echo "" >&2
	echo "HATA: Recoil/Spring oyun motoru bulunamadı (${RESOLVED_ENGINE})." >&2
	echo "Beyond All Reason (Flatpak veya yerel kurulum) yükleyin ya da --engine <yol> belirtin." >&2
	exit 1
fi

mkdir -p "${DATA_DIR}"
ensure_locale_settings
printf '%s\n' "${SCRIPT_CONTENT}" > "${STARTSCRIPT}"

exec "${RESOLVED_ENGINE}" --isolation --write-dir "${DATA_DIR}" "${STARTSCRIPT}"
