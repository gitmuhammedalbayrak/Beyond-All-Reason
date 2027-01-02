#!/usr/bin/env bash
# BAR-TR-Steampunk release package builder (.sdz + installers + SHA256SUMS.txt)
# License: GPL-2.0-or-later

set -euo pipefail

VERSION="0.1.0-mvp"
OUTPUT_DIR="dist"
DRY_RUN=0

usage() {
	cat <<'EOF'
Kullanım: packaging/build_package.sh [SEÇENEKLER]

Seçenekler:
  --version <sürüm>      Paket sürümü (varsayılan: 0.1.0-mvp)
  --output-dir <dizin>   Çıktı dizini (varsayılan: dist)
  --dry-run              Arşiv oluşturmadan paketleme planını yazdır
  -h, --help             Bu yardım mesajını göster
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--version)
			[[ $# -ge 2 ]] || { echo "HATA: --version için değer gerekli." >&2; exit 1; }
			VERSION="$2"
			shift 2
			;;
		--output-dir)
			[[ $# -ge 2 ]] || { echo "HATA: --output-dir için değer gerekli." >&2; exit 1; }
			OUTPUT_DIR="$2"
			shift 2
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
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [[ "${OUTPUT_DIR}" = /* ]]; then
	OUT_PATH="${OUTPUT_DIR}"
else
	OUT_PATH="${REPO_ROOT}/${OUTPUT_DIR}"
fi

ARCHIVE_NAME="bar-tr-steampunk-${VERSION}.sdz"
ARCHIVE_PATH="${OUT_PATH}/${ARCHIVE_NAME}"
CHECKSUM_FILE="${OUT_PATH}/SHA256SUMS.txt"

# Exclusions kept strictly in sync with springignore.txt + VCS/dev artifacts
ZIP_EXCLUDES=(
	".git/*"
	".git"
	".svn/*"
	".svn"
	".github/*"
	".github"
	".claude/*"
	".claude"
	".vscode/*"
	".vscode"
	"dist/*"
	"dist"
	"docs/*"
	"docs"
	"packaging/*"
	"packaging"
	"multiplayer/*"
	"multiplayer"
	"data/*"
	"data"
	"recoil-lua-library/*"
	"recoil-lua-library"
	"lux.toml"
	".busted"
	"CHANGELOG.md"
	"THIRD_PARTY_NOTICES.md"
	"scripts/apply_localization.py"
	"scripts/validate_i18n.py"
	"scripts/tint_textures.py"
	"scripts/host_match.sh"
	"scripts/host_match.ps1"
	"scripts/play_solo.sh"
	"scripts/play_solo.ps1"
	"*/__pycache__/*"
	"*.pyc"
	"*.swp"
)

# Sidecar artifacts copied into output directory alongside the .sdz archive
# Format: "source_rel_to_repo:dest_rel_to_out"
SIDECAR_ARTIFACTS=(
	"packaging/fedora/install-fedora.sh:install-fedora.sh"
	"packaging/fedora/bar-tr-steampunk.spec:bar-tr-steampunk.spec"
	"packaging/windows/install-windows.ps1:install-windows.ps1"
	"packaging/windows/bar-tr-steampunk.iss:bar-tr-steampunk.iss"
	"scripts/play_solo.sh:play_solo.sh"
	"scripts/play_solo.ps1:play_solo.ps1"
	"docs/assets/emblem.svg:emblem.svg"
	"THIRD_PARTY_NOTICES.md:THIRD_PARTY_NOTICES.md"
	"CHANGELOG.md:CHANGELOG.md"
	"scripts/host_match.sh:multiplayer/host_match.sh"
	"scripts/host_match.ps1:multiplayer/host_match.ps1"
)

# Optional directory copied recursively if present
MP_SRC_DIR="${REPO_ROOT}/multiplayer"
MP_DEST_DIR="${OUT_PATH}/multiplayer"

if [[ "${DRY_RUN}" -eq 1 ]]; then
	echo "=== BAR-TR-Steampunk Paketleme Planı (dry-run) ==="
	echo "Depo kökü    : ${REPO_ROOT}"
	echo "Sürüm        : ${VERSION}"
	echo "Çıktı dizini : ${OUT_PATH}"
	echo "SDZ arşivi   : ${ARCHIVE_PATH}"
	echo "SHA256 özeti : ${CHECKSUM_FILE}"
	echo ""
	echo "Arşivden hariç tutulan kalıplar (${#ZIP_EXCLUDES[@]}):"
	for pat in "${ZIP_EXCLUDES[@]}"; do
		echo "  - ${pat}"
	done
	echo ""
	echo "Yan çıktılar (sidecar artifacts):"
	for entry in "${SIDECAR_ARTIFACTS[@]}"; do
		src_rel="${entry%%:*}"
		dest_rel="${entry#*:}"
		if [[ -f "${REPO_ROOT}/${src_rel}" ]]; then
			status="[MEVCUT]"
		else
			status="[EKSİK]"
		fi
		echo "  ${status} ${src_rel} -> ${dest_rel}"
	done
	if [[ -d "${MP_SRC_DIR}" ]]; then
		echo "  [MEVCUT] multiplayer/ -> multiplayer/"
	else
		echo "  [EKSİK]  multiplayer/ -> multiplayer/"
	fi
	echo ""
	echo "Dry-run tamamlandı; hiçbir dosya oluşturulmadı."
	exit 0
fi

for cmd in zip sha256sum find sort; do
	if ! command -v "${cmd}" >/dev/null 2>&1; then
		echo "HATA: Gerekli komut bulunamadı: ${cmd}" >&2
		exit 1
	fi
done

mkdir -p "${OUT_PATH}" "${MP_DEST_DIR}"
rm -f "${ARCHIVE_PATH}" "${CHECKSUM_FILE}"

echo "[1/3] SDZ arşivi oluşturuluyor: ${ARCHIVE_PATH}"
(
	cd "${REPO_ROOT}"
	zip -q -r "${ARCHIVE_PATH}" . -x "${ZIP_EXCLUDES[@]}"
)

echo "[2/3] Kurucular, lisans bildirimleri ve multiplayer paketi kopyalanıyor..."
for entry in "${SIDECAR_ARTIFACTS[@]}"; do
	src_rel="${entry%%:*}"
	dest_rel="${entry#*:}"
	src_abs="${REPO_ROOT}/${src_rel}"
	dest_abs="${OUT_PATH}/${dest_rel}"
	if [[ -f "${src_abs}" ]]; then
		mkdir -p "$(dirname "${dest_abs}")"
		cp -f "${src_abs}" "${dest_abs}"
		if [[ "${dest_rel}" == *.sh ]]; then
			chmod +x "${dest_abs}"
		fi
	else
		echo "UYARI: Dosya bulunamadı, atlanıyor: ${src_rel}" >&2
	fi
done

if [[ -d "${MP_SRC_DIR}" ]]; then
	cp -rf "${MP_SRC_DIR}/." "${MP_DEST_DIR}/"
else
	echo "UYARI: multiplayer/ dizini bulunamadı, atlanıyor." >&2
fi

echo "[3/3] SHA256SUMS.txt üretiliyor..."
(
	cd "${OUT_PATH}"
	find . -type f ! -name 'SHA256SUMS.txt' | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r relpath; do
		sha256sum "${relpath}"
	done > SHA256SUMS.txt
)

echo "Tamamlandı:"
ls -lh "${ARCHIVE_PATH}" "${CHECKSUM_FILE}"
