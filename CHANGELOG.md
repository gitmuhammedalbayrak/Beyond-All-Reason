# Değişiklik Günlüğü (CHANGELOG)

## [0.1.0-mvp] — 2027-01-02

İlk üretime hazır MVP sürümü (`bar-tr-steampunk`). Oyun motoru fiziği, birim dengesi (HP/hasar/maliyet) ve 3D model geometrisi değiştirilmeden aşağıdaki özellikler eklendi:

### Eklenenler
- **İki Fraksiyonlu Türkçe Adlandırma:** İç teknik ID'ler (`arm` / `cor`) korunarak görünen adlar **Türkler** (`Armada`) ve **Siyonistler** (`Cortex`) olarak eşlendi (`gamedata/sidedata.lua`, `data/names_map.json`).
- **Merkezi Çeviri ve Doğrulama Altyapısı:** Mevcut Türkçe çeviriler korunarak `scripts/apply_localization.py` ve `scripts/validate_i18n.py` betikleriyle otomatik isim/terminoloji dönüşümü ve yer tutucu doğrulaması kuruldu.
- **Dinamik Dil Yönetimi (`tr` varsayılan):** `luaui/Widgets/locale_manager.lua` eklendi; oyun kapatılmadan `tr` ↔ `en` geçişi, `en` yedeği, `/lang` komutları ve hardcoded satır denetimi sağlar.
- **Opsiyonel Steampunk Tema ve Doku Kaydırıcı:** `luaui/configs/steampunk_theme.lua` palet ayarları ve geometriye dokunmayan `scripts/tint_textures.py` CLI aracı eklendi.
- **Özel LAN/IP Multiplayer MVP:** `spring-dedicated` + `startscript.txt` üreticisi (`scripts/host_match.sh`, `scripts/host_match.ps1`), paket SHA-256 checksum kilidi (`multiplayer/checksum.py`) ve Teiserver geçiş mimarisi (`docs/multiplayer-architecture.md`) eklendi.
- **Paketleme, CI/CD ve Yayın Sitesi:** Fedora (`install-fedora.sh`, `.spec`) ve Windows 11 (`install-windows.ps1`, `.iss`) kurucuları, `.github/workflows/{validate,release,pages}.yml` iş akışları ve Türkçe steampunk temalı GitHub Pages sitesi (`docs/`) eklendi.

### Değiştirilenler
- `modinfo.lua`: Resmî BAR ile karışmaması için `BAR-TR-Steampunk` (`BARTRSP`, `0.1.0-mvp`) kimliği tanımlandı.
- `luaui/main.lua`, `luaui/Widgets/tweakdefs_unit_translations.lua`, `luaui/Widgets/gui_chat.lua`: Varsayılan dil geri dönüş değeri `"en"` yerine `"tr"` yapıldı.
- `springignore.txt`: Çalışma zamanı dışı belge, paketleme ve yardımcı betik dosyaları Recoil senkronizasyon checksum'ından hariç tutuldu.
