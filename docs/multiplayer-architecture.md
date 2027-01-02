# BAR-TR-Steampunk — Çok Oyunculu Mimari Yol Haritası

Bu belge, `BAR-TR-Steampunk` (`0.1.0-mvp`) için çok oyunculu altyapının üç aşamalı mimarisini tanımlar. Tüm fazlarda temel değişmezlik kuralı korunur: `units/`, `weapons/`, `unitbasedefs/` ve oyun fiziği/dengesi değiştirilmez; istemci-sunucu senkronizasyonu SHA-256 özeti ile güvenceye alınır.

---

## Faz 1 (Mevcut MVP): LAN / Doğrudan IP + Checksum Kilidi

**Bileşenler:**
- `multiplayer/checksum.py` & `multiplayer/checksum.json` — deterministik SHA-256 çalışma zamanı parmak izi (`short_id`: 12 hex karakter).
- `multiplayer/startscript.template.txt` — Recoil/Spring `[Game]` formatında `GameType=BAR-TR-Steampunk 0.1.0-mvp;` ve `[modoptions]` (`bar_tr_checksum`, `bar_tr_checksum_full`, `language=tr`) içeren şablon.
- `scripts/host_match.sh` & `scripts/host_match.ps1` — çapraz platform başlatıcılar (`--mode host|join`, `--expected-checksum`, `--dry-run`, `--engine-dir`).
- Motor: `spring-dedicated` (headless host) veya `spring` (istemci).

```mermaid
flowchart LR
    Host["Ev Sahibi (host_match.sh / .ps1)"] --> ChecksumH["checksum.py --verify"]
    ChecksumH --> ScriptH["dist/startscript.txt"]
    ScriptH --> EngineH["spring-dedicated (UDP 8452)"]
    Guest["Katılımcı (--expected-checksum)"] --> ChecksumG["checksum.py --expected"]
    ChecksumG --> EngineG["spring"]
    EngineG -- "UDP 8452" --> EngineH
```

**Güçlü yönler:** Dış sunucu maliyeti yoktur, kurulum basittir, uyuşmayan sürümle bağlanma maç başlamadan engellenir.  
**Sınırlamalar:** NAT arkasındaki oyuncular için port yönlendirme veya yerel ağ (LAN) gerekir; otomatik eşleştirme (matchmaking) yoktur.

---

## Faz 2 (Topluluk Sunucusu): Headless Host + WireGuard VPN

**Hedef:** Sabit bir Linux sunucusunda veya topluluk içi sanal özel ağda sürekli erişilebilir maç odaları.

- **Barındırma:** `spring-dedicated` için `systemd` servisi veya hafif Docker imajı (ör. `dist/bar-tr-steampunk-0.1.0-mvp.sdz` ve harita paketi read-only volume olarak bağlanır).
- **Ağ ve Güvenlik:**
  - Doğrudan erişimde **UDP `8452`** portu güvenlik duvarından yalnızca gerekli aralığa yönlendirilir.
  - Kapalı topluluk maçları için **WireGuard VPN** ağı tercih edilir; NAT delme/port yönlendirme gereksinimi ortadan kalkar ve oyuncular özel sanal IP üzerinden bağlanır.
- **Sürüm Kilitleme:** Sunucu açılışında `python3 multiplayer/checksum.py --archive /data/bar-tr-steampunk.sdz` çalıştırılır ve aktif `short_id` topluluk duyurusunda/bot komutunda yayınlanır.

---

## Faz 3 (Tam Çevrimiçi): Self-Hosted Teiserver + Özel Lobi

**Hedef:** Resmi BAR ekosisteminden bağımsız, tamamen yerelleştirilmiş çevrimiçi lobi, eşleştirme ve otomatik paket dağıtımı.

- **Sunucu Katmanı (Teiserver):** Elixir/Phoenix tabanlı kendi kendine barındırılan (self-hosted) **Teiserver** örneği. Tachyon ve Spring lobi protokolleri üzerinden hesap yönetimi, oda listesi, derece/Elo ve maç başlatma (`startscript`) orkestrasyonunu sağlar.
- **İstemci Yönlendirmesi:** Özel `bar-lobby` veya Chobby yapılandırması resmi BAR sunucusu yerine topluluğun Teiserver adresine yönlendirilir; varsayılan arayüz dili `tr` olarak sabitlenir.
- **Otomatik Dağıtım ve Senkronizasyon:**
  - İmzalı `.sdz` arşivleri ve `rapid` deposu özel bir CDN/HTTP yansısından sunulur.
  - Her lobi odası, sunucunun `checksum.json` (`digest` ve `short_id`) değerini zorunlu kılar; istemci paketi eşleşmiyorsa otomatik güncelleme indirmeden maça katılım engellenir.
- **Gözlemlenebilirlik:** Replay/demo arşivleme, desync günlük toplama ve CI üzerinden her sürüm etiketinde otomatik `checksum.json` + `SHA256SUMS.txt` doğrulaması.
