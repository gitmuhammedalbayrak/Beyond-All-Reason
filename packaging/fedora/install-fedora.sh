#!/usr/bin/env bash
# BAR-TR-Steampunk kullanıcı seviyesi Fedora Linux kurucusu
# License: GPL-2.0-or-later

set -euo pipefail

APP_NAME="BAR-TR-Steampunk"
PKG_SLUG="bar-tr-steampunk"
DEFAULT_DATA_DIR="${HOME}/.local/state/${PKG_SLUG}"
BAR_DATA_DIR="${HOME}/.local/state/Beyond All Reason"
DESKTOP_FILE="${HOME}/.local/share/applications/${PKG_SLUG}.desktop"

DATA_DIR="${DEFAULT_DATA_DIR}"
PACKAGE_PATH=""
SDD_DIR=""
SHA256_INPUT=""
UNINSTALL=0
PURGE=0
DRY_RUN=0

usage() {
	cat <<'EOF'
Kullanım: install-fedora.sh [SEÇENEKLER]

Seçenekler:
  --data-dir <dizin>           Kurulum veri dizini (varsayılan: ~/.local/state/bar-tr-steampunk)
  --bar-dir                    Resmî BAR dizinini kullan (~/.local/state/Beyond All Reason)
  --package <dosya.sdz>        Kurulacak .sdz arşiv yolu
  --sdd-dir <dizin>            Geliştirici .sdd dizin yolu (sembolik bağlantı olarak eklenir)
  --sha256 <özet|SHA256SUMS>   Beklenen SHA-256 özeti veya SHA256SUMS.txt dosyası
  --uninstall                  Masaüstü kısayolunu ve kurulu paketi kaldır
  --purge                      --uninstall ile birlikte veri dizinini de sil
  --dry-run                    Değişiklik yapmadan yapılacak işlemleri göster
  -h, --help                   Bu yardım mesajını göster
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--data-dir)
			[[ $# -ge 2 ]] || { echo "HATA: --data-dir için dizin gerekli." >&2; exit 1; }
			DATA_DIR="$2"
			shift 2
			;;
		--bar-dir)
			DATA_DIR="${BAR_DATA_DIR}"
			shift
			;;
		--package)
			[[ $# -ge 2 ]] || { echo "HATA: --package için dosya yolu gerekli." >&2; exit 1; }
			PACKAGE_PATH="$2"
			shift 2
			;;
		--sdd-dir)
			[[ $# -ge 2 ]] || { echo "HATA: --sdd-dir için dizin yolu gerekli." >&2; exit 1; }
			SDD_DIR="$2"
			shift 2
			;;
		--sha256)
			[[ $# -ge 2 ]] || { echo "HATA: --sha256 için özet veya dosya gerekli." >&2; exit 1; }
			SHA256_INPUT="$2"
			shift 2
			;;
		--uninstall)
			UNINSTALL=1
			shift
			;;
		--purge)
			PURGE=1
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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

check_dependencies() {
	local deps=(bash python3 sha256sum unzip zip)
	local missing=()
	for dep in "${deps[@]}"; do
		if ! command -v "${dep}" >/dev/null 2>&1; then
			missing+=("${dep}")
		fi
	done
	if [[ ${#missing[@]} -gt 0 ]]; then
		echo "UYARI: Eksik sistem araçları: ${missing[*]}" >&2
		echo "Fedora'da kurmak için: sudo dnf install -y ${missing[*]}" >&2
		if [[ "${DRY_RUN}" -eq 0 && "${UNINSTALL}" -eq 0 ]]; then
			exit 1
		fi
	else
		echo "[OK] Temel bağımlılıklar mevcut: ${deps[*]}"
	fi
}

check_engine() {
	local found=""
	for bin in recoil spring spring-dedicated; do
		if command -v "${bin}" >/dev/null 2>&1; then
			found="$(command -v "${bin}")"
			break
		fi
	done
	if [[ -n "${found}" ]]; then
		echo "[OK] Recoil/Spring motoru bulundu: ${found}"
	else
		echo "NOT: PATH üzerinde Recoil/Spring motoru (recoil, spring veya spring-dedicated) bulunamadı."
		echo "     BAR-TR-Steampunk paketi oyun motorunu içermez."
		echo "     Uyumlu Recoil Engine / Beyond All Reason çalıştırılabilir dosyasını ayrıca kurup"
		echo "     'games/' dizinini bu veri dizinine bağlayabilirsiniz: ${DATA_DIR}"
	fi
}

verify_sha256() {
	local file_path="$1"
	local spec="$2"
	local expected=""
	local actual=""
	local base_name=""

	base_name="$(basename "${file_path}")"
	actual="$(sha256sum "${file_path}" | awk '{print tolower($1)}')"

	if [[ -f "${spec}" ]]; then
		expected="$(awk -v target="${base_name}" '
			{
				hash = tolower($1)
				fname = $2
				sub(/^\*/, "", fname)
				sub(/^.*\//, "", fname)
				if (fname == target) {
					print hash
					exit
				}
			}
		' "${spec}")"
		if [[ -z "${expected}" ]]; then
			echo "HATA: ${spec} içinde '${base_name}' için SHA-256 kaydı bulunamadı." >&2
			exit 1
		fi
	else
		expected="$(printf '%s' "${spec}" | tr '[:upper:]' '[:lower:]')"
	fi

	if [[ "${actual}" != "${expected}" ]]; then
		echo "HATA: SHA-256 doğrulaması başarısız!" >&2
		echo "  Beklenen: ${expected}" >&2
		echo "  Bulunan : ${actual}" >&2
		exit 1
	fi
	echo "[OK] SHA-256 doğrulandı (${base_name}): ${actual}"
}

update_springsettings() {
	local cfg_path="$1"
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
    matched_key = None
    for key, val in defaults.items():
        if re.match(rf"^\s*{re.escape(key)}\s*=", line, re.IGNORECASE):
            matched_key = key
            if key not in found:
                out_lines.append(f"{key} = {val}\n")
                found.add(key)
            break
    if matched_key is None:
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

find_solo_source() {
	local candidates=(
		"${SCRIPT_DIR}/play_solo.sh"
		"${SCRIPT_DIR}/../play_solo.sh"
		"${SCRIPT_DIR}/../../scripts/play_solo.sh"
	)
	for cand in "${candidates[@]}"; do
		if [[ -f "${cand}" ]]; then
			printf '%s\n' "${cand}"
			return 0
		fi
	done
	return 1
}

find_multiplayer_dir() {
	local candidates=(
		"${SCRIPT_DIR}/multiplayer"
		"${SCRIPT_DIR}/../multiplayer"
		"${SCRIPT_DIR}/../../multiplayer"
	)
	for cand in "${candidates[@]}"; do
		if [[ -d "${cand}" ]]; then
			printf '%s\n' "${cand}"
			return 0
		fi
	done
	return 1
}

find_icon_source() {
	local candidates=(
		"${SCRIPT_DIR}/emblem.svg"
		"${SCRIPT_DIR}/../emblem.svg"
		"${SCRIPT_DIR}/../../docs/assets/emblem.svg"
	)
	for cand in "${candidates[@]}"; do
		if [[ -f "${cand}" ]]; then
			printf '%s\n' "${cand}"
			return 0
		fi
	done
	return 1
}

find_launcher_source() {
	local candidates=(
		"${SCRIPT_DIR}/multiplayer/host_match.sh"
		"${SCRIPT_DIR}/host_match.sh"
		"${SCRIPT_DIR}/../multiplayer/host_match.sh"
		"${SCRIPT_DIR}/../../scripts/host_match.sh"
	)
	for cand in "${candidates[@]}"; do
		if [[ -f "${cand}" ]]; then
			printf '%s\n' "${cand}"
			return 0
		fi
	done
	return 1
}

ICON_DEST="${HOME}/.local/share/icons/hicolor/scalable/apps/${PKG_SLUG}.svg"

if [[ "${UNINSTALL}" -eq 1 ]]; then
	echo "=== ${APP_NAME} Kaldırma ==="
	echo "Veri dizini     : ${DATA_DIR}"
	echo "Masaüstü dosyası: ${DESKTOP_FILE}"
	if [[ "${DRY_RUN}" -eq 1 ]]; then
		echo "[dry-run] Kaldırılacak: ${DESKTOP_FILE}"
		echo "[dry-run] Kaldırılacak: ${ICON_DEST}"
		echo "[dry-run] Kaldırılacak: ${DATA_DIR}/games/${PKG_SLUG}*.sdz"
		echo "[dry-run] Kaldırılacak: ${DATA_DIR}/games/${PKG_SLUG}.sdd"
		echo "[dry-run] Kaldırılacak: ${DATA_DIR}/bin/${PKG_SLUG}-host"
		echo "[dry-run] Kaldırılacak: ${DATA_DIR}/bin/${PKG_SLUG}-solo"
		echo "[dry-run] Kaldırılacak: ${DATA_DIR}/multiplayer"
		if [[ "${PURGE}" -eq 1 ]]; then
			echo "[dry-run] --purge nedeniyle tüm dizin silinecek: ${DATA_DIR}"
		fi
		exit 0
	fi

	rm -f "${DESKTOP_FILE}" "${ICON_DEST}"
	rm -f "${DATA_DIR}/games/${PKG_SLUG}"*.sdz
	rm -rf "${DATA_DIR}/games/${PKG_SLUG}.sdd" "${DATA_DIR}/multiplayer"
	rm -f "${DATA_DIR}/bin/${PKG_SLUG}-host" "${DATA_DIR}/bin/${PKG_SLUG}-solo"
	if command -v update-desktop-database >/dev/null 2>&1; then
		update-desktop-database "$(dirname "${DESKTOP_FILE}")" >/dev/null 2>&1 || true
	fi
	if [[ "${PURGE}" -eq 1 ]]; then
		rm -rf "${DATA_DIR}"
		echo "[OK] Veri dizini tamamen silindi: ${DATA_DIR}"
	else
		echo "[OK] Paket ve kısayol kaldırıldı (ayarlar korundu; tam silmek için --purge kullanın)."
	fi
	exit 0
fi

# Auto-discover package if neither --package nor --sdd-dir was specified
if [[ -z "${PACKAGE_PATH}" && -z "${SDD_DIR}" ]]; then
	shopt -s nullglob
	local_sdz=("${SCRIPT_DIR}/${PKG_SLUG}-"*.sdz "${PWD}/${PKG_SLUG}-"*.sdz "${PWD}/dist/${PKG_SLUG}-"*.sdz)
	shopt -u nullglob
	if [[ ${#local_sdz[@]} -gt 0 ]]; then
		PACKAGE_PATH="${local_sdz[0]}"
	fi
fi

if [[ -n "${PACKAGE_PATH}" && -n "${SDD_DIR}" ]]; then
	echo "HATA: --package ve --sdd-dir aynı anda kullanılamaz." >&2
	exit 1
fi

GAMES_DIR="${DATA_DIR}/games"
BIN_DIR="${DATA_DIR}/bin"
SETTINGS_FILE="${DATA_DIR}/springsettings.cfg"
LAUNCHER_DEST="${BIN_DIR}/${PKG_SLUG}-host"
SOLO_DEST="${BIN_DIR}/${PKG_SLUG}-solo"
LAUNCHER_SRC=""
if LAUNCHER_SRC="$(find_launcher_source)"; then
	:
else
	LAUNCHER_SRC=""
fi
SOLO_SRC=""
if SOLO_SRC="$(find_solo_source)"; then
	:
else
	SOLO_SRC=""
fi

echo "=== ${APP_NAME} Fedora Kurucusu ==="
echo "Veri dizini     : ${DATA_DIR}"
echo "Oyun dizini     : ${GAMES_DIR}"
echo "Ayar dosyası    : ${SETTINGS_FILE}"
echo "Masaüstü dosyası: ${DESKTOP_FILE}"
if [[ -n "${PACKAGE_PATH}" ]]; then
	echo "Kaynak (.sdz)   : ${PACKAGE_PATH}"
elif [[ -n "${SDD_DIR}" ]]; then
	echo "Kaynak (.sdd)   : ${SDD_DIR}"
else
	echo "Kaynak          : (belirtilmedi / otomatik bulunamadı)"
fi
if [[ -n "${LAUNCHER_SRC}" ]]; then
	echo "Başlatıcı       : ${LAUNCHER_SRC} -> ${LAUNCHER_DEST}"
fi

check_dependencies
check_engine

if [[ "${DRY_RUN}" -eq 1 ]]; then
	echo ""
	echo "[dry-run] Dizinler oluşturulacak: ${GAMES_DIR}, ${BIN_DIR}, $(dirname "${DESKTOP_FILE}")"
	if [[ -n "${SHA256_INPUT}" ]]; then
		echo "[dry-run] SHA-256 doğrulaması yapılacak: ${SHA256_INPUT}"
	fi
	if [[ -n "${PACKAGE_PATH}" ]]; then
		echo "[dry-run] Kopyalanacak: ${PACKAGE_PATH} -> ${GAMES_DIR}/$(basename "${PACKAGE_PATH}")"
	elif [[ -n "${SDD_DIR}" ]]; then
		echo "[dry-run] Bağlanacak (symlink): ${SDD_DIR} -> ${GAMES_DIR}/${PKG_SLUG}.sdd"
	else
		echo "[dry-run] Paket yolu verilmedi; gerçek kurulum için --package <dosya.sdz> veya --sdd-dir <dizin> belirtin."
	fi
	echo "[dry-run] Güncellenecek: ${SETTINGS_FILE} (language = tr)"
	echo "[dry-run] Oluşturulacak: ${DESKTOP_FILE}"
	echo "Dry-run tamamlandı; hiçbir değişiklik yapılmadı."
	exit 0
fi

if [[ -z "${PACKAGE_PATH}" && -z "${SDD_DIR}" ]]; then
	echo "HATA: Kurulacak paket bulunamadı. --package <dosya.sdz> veya --sdd-dir <dizin> belirtin." >&2
	exit 1
fi

mkdir -p "${GAMES_DIR}" "${BIN_DIR}" "$(dirname "${DESKTOP_FILE}")"

if [[ -n "${PACKAGE_PATH}" ]]; then
	if [[ ! -f "${PACKAGE_PATH}" ]]; then
		echo "HATA: Paket dosyası bulunamadı: ${PACKAGE_PATH}" >&2
		exit 1
	fi
	if [[ -n "${SHA256_INPUT}" ]]; then
		verify_sha256 "${PACKAGE_PATH}" "${SHA256_INPUT}"
	fi
	rm -f "${GAMES_DIR}/${PKG_SLUG}"*.sdz
	cp -f "${PACKAGE_PATH}" "${GAMES_DIR}/$(basename "${PACKAGE_PATH}")"
	echo "[OK] Paket kuruldu: ${GAMES_DIR}/$(basename "${PACKAGE_PATH}")"
elif [[ -n "${SDD_DIR}" ]]; then
	SDD_ABS="$(cd "${SDD_DIR}" && pwd)"
	if [[ ! -f "${SDD_ABS}/modinfo.lua" ]]; then
		echo "HATA: Geçerli bir .sdd dizini değil (modinfo.lua bulunamadı): ${SDD_ABS}" >&2
		exit 1
	fi
	rm -rf "${GAMES_DIR}/${PKG_SLUG}.sdd"
	ln -sfn "${SDD_ABS}" "${GAMES_DIR}/${PKG_SLUG}.sdd"
	echo "[OK] Geliştirici .sdd dizini bağlandı: ${GAMES_DIR}/${PKG_SLUG}.sdd -> ${SDD_ABS}"
fi

update_springsettings "${SETTINGS_FILE}"
echo "[OK] Türkçe dil ayarı uygulandı (language = tr, language_english_unit_names = 0): ${SETTINGS_FILE}"

if [[ -n "${LAUNCHER_SRC}" ]]; then
	cp -f "${LAUNCHER_SRC}" "${LAUNCHER_DEST}"
	chmod +x "${LAUNCHER_DEST}"
fi

MP_SRC=""
if MP_SRC="$(find_multiplayer_dir)"; then
	rm -rf "${DATA_DIR}/multiplayer"
	mkdir -p "${DATA_DIR}/multiplayer"
	cp -a "${MP_SRC}/." "${DATA_DIR}/multiplayer/"
	echo "[OK] Multiplayer dosyaları kopyalandı: ${DATA_DIR}/multiplayer"
fi

ICON_LINE=""
ICON_SRC=""
if ICON_SRC="$(find_icon_source)"; then
	mkdir -p "$(dirname "${ICON_DEST}")"
	cp -f "${ICON_SRC}" "${ICON_DEST}"
	ICON_LINE="Icon=${PKG_SLUG}"
	echo "[OK] Uygulama simgesi kuruldu: ${ICON_DEST}"
fi

if [[ -n "${SOLO_SRC}" ]]; then
	cp -f "${SOLO_SRC}" "${SOLO_DEST}"
	chmod +x "${SOLO_DEST}"
	EXEC_CMD="bash \"${SOLO_DEST}\""
elif [[ -n "${LAUNCHER_SRC}" ]]; then
	EXEC_CMD="bash \"${LAUNCHER_DEST}\""
else
	cat > "${LAUNCHER_DEST}" <<EOF
#!/usr/bin/env bash
echo "${APP_NAME} veri dizini: ${DATA_DIR}"
echo "Başlatıcı betik bulunamadı."
EOF
	chmod +x "${LAUNCHER_DEST}"
	EXEC_CMD="bash \"${LAUNCHER_DEST}\""
fi

TMP_DESKTOP="$(mktemp "$(dirname "${DESKTOP_FILE}")/.${PKG_SLUG}.XXXXXX.desktop")"
cat > "${TMP_DESKTOP}" <<EOF
[Desktop Entry]
Type=Application
Name=${APP_NAME}
GenericName=Gerçek Zamanlı Strateji (Türkçe Steampunk)
Comment=Beyond All Reason tabanlı Türkçe Steampunk topluluk çatalı
Exec=${EXEC_CMD}
${ICON_LINE}
Terminal=true
Categories=Game;StrategyGame;
EOF
chmod 0644 "${TMP_DESKTOP}"
mv -f "${TMP_DESKTOP}" "${DESKTOP_FILE}"

if command -v update-desktop-database >/dev/null 2>&1; then
	update-desktop-database "$(dirname "${DESKTOP_FILE}")" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
	gtk-update-icon-cache -q -t "${HOME}/.local/share/icons/hicolor" >/dev/null 2>&1 || true
fi

echo "[OK] Masaüstü kısayolu oluşturuldu: ${DESKTOP_FILE}"
echo ""
echo "Kurulum tamamlandı!"
