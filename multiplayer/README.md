# BAR-TR-Steampunk Çok Oyunculu (MVP)

Bu dizin, `BAR-TR-Steampunk` (`0.1.0-mvp`) için LAN ve doğrudan IP üzerinden senkronize maç kurmaya yönelik araçları içerir.

## Fraksiyon Eşlemesi

Motor, AI ve startscript uyumluluğu için iç teknik isimler korunur:

| CLI `--faction` / `-Faction` | Teknik `Side` | Görünen Ad (TR) | Rakip `Side` |
| :--- | :--- | :--- | :--- |
| `turkler` | `Armada` | **Türkler** | `Cortex` |
| `siyonistler` | `Cortex` | **Siyonistler** | `Armada` |

## 1. Checksum Üretme ve Doğrulama

Tüm oyuncuların birebir aynı oyun verisi, arayüz ve çeviri dosyalarını kullandığını garantilemek için `multiplayer/checksum.py` (yalnızca Python 3 standart kütüphanesi) kullanılır:

```bash
# Manifesti üret (multiplayer/checksum.json)
python3 multiplayer/checksum.py --generate

# Yerel dosyaları manifest ile doğrula
python3 multiplayer/checksum.py --verify

# Ev sahibinden alınan kısa özet (short_id) veya tam SHA-256 ile doğrula
python3 multiplayer/checksum.py --expected <12-karakter-short_id>

# Yalnızca kısa özeti yazdır
python3 multiplayer/checksum.py --print-short

# Paketlenmiş bir .sdz arşivinin tam SHA-256 özetini hesapla
python3 multiplayer/checksum.py --archive dist/bar-tr-steampunk-0.1.0-mvp.sdz
```

- Varsayılan (`fast`) mod; `modinfo.lua`, `init.lua`, `modoptions.lua`, `EngineOptions.lua` ve `gamedata/`, `units/`, `weapons/`, `unitbasedefs/`, `luarules/`, `luaui/`, `language/`, `modules/` altındaki `springignore.txt` dışı dosyaları özetler.
- Tüm depoyu özetlemek için `--full` parametresi eklenebilir.

## 2. LAN / Doğrudan IP Maç Kurma (Ev Sahibi)

Güvenlik duvarında ve yönlendiricide **UDP `8452`** portunun açık olduğundan emin olun.

### Linux / Fedora

```bash
# Sadece doğrulama ve startscript üretimi (motor olmadan test)
bash scripts/host_match.sh --mode host --player Komutan --faction turkler \
  --map "Comet Catcher Redux" --port 8452 --dry-run

# Gerçek başlatma (engine ikilileri PATH'te değilse --engine-dir ekleyin)
bash scripts/host_match.sh --mode host --player Komutan --faction turkler \
  --map "Comet Catcher Redux" --port 8452 --engine-dir /opt/recoil
```

### Windows (PowerShell 5.1 / 7+)

```powershell
# Sadece doğrulama ve startscript üretimi
.\scripts\host_match.ps1 -Mode host -Player "Komutan" -Faction turkler `
  -Map "Comet Catcher Redux" -Port 8452 -DryRun

# Gerçek başlatma
.\scripts\host_match.ps1 -Mode host -Player "Komutan" -Faction turkler `
  -Map "Comet Catcher Redux" -Port 8452 -EngineDir "C:\BAR\recoil"
```

Maç sonunda konsolda yazdırılan **12 karakterlik `Checksum` (`short_id`)** değerini katılacak oyuncularla paylaşın.

## 3. Maça Katılma (`--expected-checksum` Zorunlu Doğrulama)

```bash
# Linux
bash scripts/host_match.sh --mode join --player Misafir --faction siyonistler \
  --host-ip 192.168.1.10 --port 8452 --expected-checksum <HOST_SHORT_ID>
```

```powershell
# Windows
.\scripts\host_match.ps1 -Mode join -Player "Misafir" -Faction siyonistler `
  -HostIp "192.168.1.10" -Port 8452 -ExpectedChecksum "<HOST_SHORT_ID>"
```

Eğer yerel checksum ev sahibinin verdiği `--expected-checksum` ile eşleşmezse betik Türkçe bir uyarı verir ve `1` koduyla çıkarak desync riskini engeller.

## 4. Tek Kişilik / AI Test Maçı

```bash
bash scripts/host_match.sh --mode host --player Komutan --faction turkler \
  --ai SimpleDefenderAI --dry-run
```

Desteklenen `--ai` değerleri: `BARb`, `SimpleDefenderAI`, `NullAI`, `none`.
