# Çoklu Dil (i18n) Geliştirici Kılavuzu

`BAR-TR-Steampunk` yerelleştirme mimarisi, oyun içi tek bir Lua dosyasını bile düzenlemeden yeni dillerin eklenip canlı değiştirilebilmesi için tasarlanmıştır.

---

## 1. Dizin Düzeni

- **`language/en/*.json`**: Şema ve yedek (fallback) kaynak dili (`commands.json`, `features.json`, `interface.json`, `tips.json`, `units.json`).
- **`language/<code>/*.json`**: Hedef dilin çeviri dosyaları (ör. `language/tr/`).
  > **Önemli:** `language/<code>/` dizinine yalnızca çeviri dosyalarını koyun (`*.json`). Üst düzey meta veriler `language/locales.json` dosyasında tutulur; çünkü `modules/i18n/i18n.lua` bir dil dizinindeki tüm `.json` dosyalarını çeviri tablosu olarak yükler.
- **`language/locales.json`**: Tüm dillerin görünen adlarını ve varsayılanlarını tanımlayan kayıt dosyası.
- **`data/names_map.json`**: Türkçe (`tr`) için merkezi fraksiyon/birim/arayüz kural ve üstüne yazma dosyası.
- **`data/locales/<code>.json`**: Diğer diller (ör. `az`, `de`, `pt_BR`) için aynı şemaya sahip kural ve üstüne yazma dosyaları.

---

## 2. Birim İsimlerinin Varsayılan Dili

`modules/i18n/i18nlib/i18n/init.lua` ve `luaui/Widgets/locale_manager.lua` artık `language_english_unit_names` ayarını varsayılan olarak `0` tutar. Böylece seçili dilde çevrilmiş birim isimleri (ör. `Ejderha Dişleri`) doğrudan gösterilir; isteyen oyuncular **Ayarlar → Dil** menüsünden İngilizce birim adlarını tekrar açabilir.

---

## 3. Yeni Bir Dil Ekleme (3 Komut)

```bash
# 1. Yeni dili iskeletle (language/az/*.json, data/locales/az.json, language/locales.json)
python3 scripts/apply_localization.py --init-locale az --native-name "Azərbaycan"

# 2. Çevirileri veya data/locales/az.json kurallarını doldurup uygula
python3 scripts/apply_localization.py --locale az --stats

# 3. Şema, yer tutucu ve eksik anahtar doğrulamasını çalıştır
python3 scripts/validate_i18n.py --locale az --strict-untranslated
```

`luaui/Widgets/locale_manager.lua`, açılışta `language/locales.json` ve `language/` altındaki tüm dizinleri otomatik keşfeder:
- `/lang list` — keşfedilen tüm dilleri listeler
- `/lang <code>` — oyunu kapatmadan ilgili dile geçer (ör. `/lang tr`, `/lang en`, `/lang az`)
- `/lang reload` — aktif dil JSON'larını VFS üzerinden belleğe yeniden yükler
- `/lang audit` — eksik anahtarları ve `LanguageChanged` içermeyen widget'ları raporlar

---

## 4. `data/names_map.json` / `data/locales/<code>.json` Şeması

| Bölüm | Amaç |
| :--- | :--- |
| `meta` | Paket, dil kodu, görünen ad ve fallback bilgisi |
| `factions` | Fraksiyon görünen adları (`arm`, `cor`) |
| `terminology_rules` | Yer tutucu ve URL korumalı sıralı regex dönüşümleri |
| `units` | Birim bazlı ad/açıklama üstüne yazmaları (`tr_name`/`tr_desc` veya `name`/`desc`) |
| `features_overrides` | `features.json` için noktalı anahtar üstüne yazmaları |
| `commands_overrides` | `commands.json` için noktalı anahtar üstüne yazmaları |
| `tips_overrides` | `tips.json` için noktalı anahtar üstüne yazmaları |
| `interface_overrides` | `interface.json` için noktalı anahtar üstüne yazmaları |

---

## 5. CI Doğrulaması

Her push ve PR'da `.github/workflows/validate.yml` aşağıdakileri zorunlu kılar:
1. `python3 scripts/validate_i18n.py --strict-untranslated` (0 eksik, 0 yer tutucu hatası, 0 İngilizce kalan birim/özellik adı)
2. `python3 scripts/apply_localization.py --check` (idempotent üretim garantisi)
