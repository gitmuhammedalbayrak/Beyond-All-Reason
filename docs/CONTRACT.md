# BAR-TR-Steampunk — Gate 0 Arayüz ve Sahiplik Sözleşmesi (`v0.1.0-mvp`)

Bu belge, `BAR-TR-Steampunk` MVP çalışmasında Orkestratör ve 4 uzman ajanın çakışmasız ve deterministik biçimde çalışması için kilitlenen tek doğruluk kaynağıdır.

---

## 1. Doğrulanmış Depo ve Dizin Yapısı

- **Workspace kökü:** `/home/fedg/İndirilenler/BAR` (git deposu değildir)
- **Gerçek BAR git deposu:** `/home/fedg/İndirilenler/BAR/BAR.sdd`
  - Aktif dal: `add-turkish-localization`
  - Uzak depolar: `origin` (`beyond-all-reason/Beyond-All-Reason`), `fork` (`gitmuhammedalbayrak/Beyond-All-Reason`)
  - Dokunulmayacak mevcut değişiklikler: `singleplayer/scenarios/scenario001.lua` – `scenario024.lua`
  - Dokunulmayacak harici klasör/dosyalar: `../bar-lobby/`, `../validate_tr.py`
- **Büyük/küçük harf duyarlı gerçek yollar (Linux):**
  - `gamedata/sidedata.lua` & `gamedata/sides_enum.lua`
  - `language/en/` & `language/tr/` (`commands.json`, `features.json`, `interface.json`, `tips.json`, `units.json`)
  - `luaui/Widgets/` (**büyük `W`** — `barwidgets.lua:91` ile doğrulandı; `luaui/widgets/` **kullanılmaz**)
  - `luaui/configs/`
  - `luaui/main.lua`
  - `luaui/Widgets/gui_language.lua`
  - `luaui/Widgets/tweakdefs_unit_translations.lua`
  - `luaui/Widgets/gui_chat.lua`
  - `unittextures/` (12 adet arm/cor `.dds` dosyası)
  - `scripts/` (oyun içi birim animasyonları yanında dış araç betikleri bulunur; tüm dış araçlar `springignore.txt` içine eklenir)

---

## 2. Kilitli Paket ve Yerelleştirme Sabitleri

| Anahtar | Değer |
| :--- | :--- |
| Paket slug (`package`) | `bar-tr-steampunk` |
| Görünen ad (`name`) | `BAR-TR-Steampunk` |
| Kısa ad (`shortName` / `shortGame`) | `BARTRSP` |
| Sürüm (`version`) | `0.1.0-mvp` |
| Startscript `GameType` | `BAR-TR-Steampunk 0.1.0-mvp` |
| Varsayılan dil (`default_locale`) | `tr` |
| Yedek dil (`fallback_locale`) | `en` |
| Çıktı `.sdz` arşivi | `dist/bar-tr-steampunk-0.1.0-mvp.sdz` |
| Çıktı `.sdd` dizini | `bar-tr-steampunk.sdd` |
| Doğrulama manifesti | `dist/SHA256SUMS.txt` |

**Değişmezlik kuralı (Hard Invariant):** `units/`, `weapons/`, `unitbasedefs/`, `objects3d/` ve oyun fiziği / HP / hasar / maliyet dengesi üzerinde **sıfır değişiklik** yapılır.

---

## 3. Fraksiyon Eşleme Sözleşmesi

Motor, AI ve startscript uyumluluğu için iç teknik ID'ler ve `sidedata.lua` sırası (`Armada`, `Cortex`, `Random`, `Legion`) **korunur**. Yeni isimler görünen ad katmanında (`displayName` + `i18n`) sunulur:

| Teknik ID (`sides_enum`) | `sidedata.name` | Görünen Ad (TR) | Görünen Ad (EN) | `i18nKey` | Steampunk Paleti |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `arm` | `Armada` | **Türkler** | Turks | `units.factions.arm` | Bakır `#B87333`, Bronz `#8C5A2B`, Koyu Turkuaz `#0E4D64`, Lacivert `#13293D` |
| `cor` | `Cortex` | **Siyonistler** | Zionists | `units.factions.cor` | Pirinç `#C5A059`, Eskitilmiş Altın `#A6843E`, Gümüşi Beyaz `#DCE3EA` |

Mevcut `language/tr/*.json` çevirileri (6.311 / 6.517 anahtar, %96.8 kapsam, 0 hata) **korunur**; fraksiyon yeniden adlandırması ve `data/names_map.json` kuralları üstüne uygulanır.

---

## 4. Münhasır Dosya Sahipliği (Çakışma Yasağı)

| Ajan | Sahiplenilen Dosyalar / Dizinler |
| :--- | :--- |
| **Orkestratör (Lead)** | `docs/CONTRACT.md`, `modinfo.lua`, `springignore.txt`, `CHANGELOG.md`, `THIRD_PARTY_NOTICES.md` |
| **Ajan A (Veri & i18n)** | `gamedata/sidedata.lua`, `data/names_map.json`, `scripts/apply_localization.py`, `scripts/validate_i18n.py`, `language/tr/*.json` |
| **Ajan B (LuaUI & Tema)** | `luaui/main.lua`, `luaui/Widgets/tweakdefs_unit_translations.lua`, `luaui/Widgets/gui_chat.lua`, `luaui/Widgets/locale_manager.lua`, `luaui/configs/steampunk_theme.lua`, `scripts/tint_textures.py` |
| **Ajan C (Multiplayer)** | `multiplayer/startscript.template.txt`, `multiplayer/checksum.py`, `multiplayer/checksum.json`, `multiplayer/README.md`, `scripts/host_match.sh`, `scripts/host_match.ps1`, `docs/multiplayer-architecture.md` |
| **Ajan D (Paketleme & Web)** | `packaging/build_package.sh`, `packaging/fedora/install-fedora.sh`, `packaging/fedora/bar-tr-steampunk.spec`, `packaging/windows/install-windows.ps1`, `packaging/windows/bar-tr-steampunk.iss`, `.github/workflows/validate.yml`, `.github/workflows/release.yml`, `.github/workflows/pages.yml`, `docs/index.html`, `docs/assets/style.css`, `docs/assets/app.js`, `docs/assets/emblem.svg` |

---

## 5. Modüller Arası Arayüz Şemaları

### 5.1 `data/names_map.json`
Üst düzey zorunlu anahtarlar:
- `meta`: `{ "package", "version", "default_locale", "fallback_locale" }`
- `factions`: `{ "arm": {...}, "cor": {...} }`
- `terminology_rules`: sıralı regex/string dönüşüm kuralları
- `units`: `{ "<unitDefName>": { "tr_name", "tr_desc", "en_name" } }`
- `interface_overrides`: `{ "<dotted.i18n.key>": "<tr_value>" }`

### 5.2 `WG.LocaleManager` (`luaui/Widgets/locale_manager.lua`)
Dışa aktarılan API fonksiyonları:
- `getLocale() -> string`
- `getAvailableLocales() -> table`
- `reload(lang?) -> boolean`
- `setLocale(lang) -> boolean`
- `t(key, params?) -> string`
- `registerListener(id, fn)`
- `unregisterListener(id)`
- `auditHardcoded() -> table`
- `getHardcodedAudit() -> table`

### 5.3 `luaui/configs/steampunk_theme.lua`
Dönen Lua tablosu:
- `enabled_by_default = false`
- `factions.arm` (`primary`, `secondary`, `accent`, `deep`)
- `factions.cor` (`primary`, `secondary`, `accent`, `deep`)
- `ui` (koyu pirinç/bakır arayüz yüzey, kenarlık, vurgu ve metin renkleri)

### 5.4 `multiplayer/checksum.json`
Zorunlu JSON alanları:
- `package`: `"bar-tr-steampunk"`
- `version`: `"0.1.0-mvp"`
- `algorithm`: `"sha256"`
- `short_id`: 12 karakterlik kısa özet
- `digest`: tam SHA-256 hex özet
- `file_count`: taranan çalışma zamanı dosya sayısı
- `generated_at`: ISO-8601 UTC zaman damgası

---

## 6. Kapılar (Gates)

- **Gate 0 (Tamamlandı):** Sözleşme ve kök dosyalar kilitlendi; Ajan A, B, C ve D paralel başlatılabilir.
- **Gate 1 (Birleştirme & Doğrulama):** Tüm ajanların öz doğrulamaları tamamlanır, Orkestratör `multiplayer/checksum.json` dosyasını birleşmiş son durum üzerinde yeniden üretir ve çapraz doğrulama komutlarını çalıştırır.
