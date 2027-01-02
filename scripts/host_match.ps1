#Requires -Version 5.1
<#
.SYNOPSIS
    BAR-TR-Steampunk (0.1.0-mvp) LAN / Doğrudan IP maç başlatma betiği (Windows PowerShell).
.DESCRIPTION
    Checksum manifestini doğrular, startscript.txt dosyasını üretir ve Recoil/Spring
    motor ikilisini (spring-dedicated.exe / spring.exe) başlatır.
#>
[CmdletBinding()]
param(
    [ValidateSet("host", "join")]
    [string]$Mode = "host",

    [string]$Player = "Komutan",

    [ValidateSet("turkler", "siyonistler")]
    [string]$Faction = "turkler",

    [string]$Map = "Comet Catcher Redux",

    [string]$HostIp = "",

    [ValidateRange(1, 65535)]
    [int]$Port = 8452,

    [ValidateSet("BARb", "SimpleDefenderAI", "NullAI", "none")]
    [string]$Ai = "none",

    [string]$ExpectedChecksum = "",

    [string]$EngineDir = "",

    [string]$Output = "dist\startscript.txt",

    [switch]$DryRun,

    [switch]$SkipChecksum
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = (Resolve-Path (Join-Path $ScriptDir "..")).Path
$TemplatePath = Join-Path $RepoRoot "multiplayer\startscript.template.txt"
$ChecksumScript = Join-Path $RepoRoot "multiplayer\checksum.py"
$ChecksumManifest = Join-Path $RepoRoot "multiplayer\checksum.json"

if ([string]::IsNullOrWhiteSpace($Output)) {
    throw "Output yolu boş olamaz."
}
if (-not [System.IO.Path]::IsPathRooted($Output)) {
    $OutputPath = Join-Path $RepoRoot $Output
} else {
    $OutputPath = $Output
}

if ($Mode -eq "host") {
    $IsHost = "1"
    if ([string]::IsNullOrWhiteSpace($HostIp)) { $HostIp = "0.0.0.0" }
} else {
    $IsHost = "0"
    if ([string]::IsNullOrWhiteSpace($HostIp)) { $HostIp = "127.0.0.1" }
}

if ($Faction -eq "turkler") {
    $PlayerSide = "Armada"
    $OpponentSide = "Cortex"
    $FactionLabel = "Türkler (Armada)"
} else {
    $PlayerSide = "Cortex"
    $OpponentSide = "Armada"
    $FactionLabel = "Siyonistler (Cortex)"
}

if (-not (Test-Path -LiteralPath $TemplatePath -PathType Leaf)) {
    Write-Error "Startscript şablonu bulunamadı: $TemplatePath"
    exit 1
}

function Get-PythonCommand {
    foreach ($cmd in @("python3", "python", "py")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    return $null
}

$ChecksumShort = "skipped"
$ChecksumDigest = "skipped"

if (-not $SkipChecksum) {
    $PythonBin = Get-PythonCommand
    if (-not $PythonBin) {
        Write-Error "[HATA] Python 3 bulunamadı. Lütfen Python 3 yükleyin."
        exit 1
    }
    if (-not (Test-Path -LiteralPath $ChecksumScript -PathType Leaf)) {
        Write-Error "[HATA] Checksum betiği bulunamadı: $ChecksumScript"
        exit 1
    }
    if (-not (Test-Path -LiteralPath $ChecksumManifest -PathType Leaf)) {
        Write-Error "[HATA] Checksum manifesti bulunamadı: $ChecksumManifest. Önce 'python multiplayer/checksum.py --generate' çalıştırın."
        exit 1
    }

    $VerifyArgs = @($ChecksumScript, "--repo-root", $RepoRoot, "--verify", $ChecksumManifest)
    if (-not [string]::IsNullOrWhiteSpace($ExpectedChecksum)) {
        $VerifyArgs += @("--expected", $ExpectedChecksum)
    }

    & $PythonBin @VerifyArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Error "[HATA] Checksum doğrulaması başarısız! Maç başlatma iptal edildi."
        exit 1
    }

    $ManifestObj = Get-Content -LiteralPath $ChecksumManifest -Raw -Encoding UTF8 | ConvertFrom-Json
    $ChecksumShort = [string]$ManifestObj.short_id
    $ChecksumDigest = [string]$ManifestObj.digest
} else {
    Write-Warning "[UYARI] -SkipChecksum etkin; senkronizasyon doğrulaması atlandı!"
    if (Test-Path -LiteralPath $ChecksumManifest -PathType Leaf) {
        $ManifestObj = Get-Content -LiteralPath $ChecksumManifest -Raw -Encoding UTF8 | ConvertFrom-Json
        $ChecksumShort = [string]$ManifestObj.short_id
        $ChecksumDigest = [string]$ManifestObj.digest
    }
}

if ($Ai -eq "none") {
    $AiBlock = ""
} else {
    $AiBlock = @(
        "`t[ai1]"
        "`t{"
        "`t`tHost=0;"
        "`t`tIsFromDemo=0;"
        "`t`tName=$Ai(1);"
        "`t`tShortName=$Ai;"
        "`t`tTeam=1;"
        "`t`tVersion=<not-versioned>;"
        "`t}"
        ""
    ) -join "`n"
}

$TemplateContent = [System.IO.File]::ReadAllText($TemplatePath, [System.Text.Encoding]::UTF8)
$Replacements = [ordered]@{
    "__MAP_NAME__"        = $Map
    "__HOST_IP__"         = $HostIp
    "__HOST_PORT__"       = [string]$Port
    "__IS_HOST__"         = $IsHost
    "__PLAYER_NAME__"     = $Player
    "__PLAYER_SIDE__"     = $PlayerSide
    "__OPPONENT_SIDE__"   = $OpponentSide
    "__CHECKSUM_SHORT__"  = $ChecksumShort
    "__CHECKSUM_DIGEST__" = $ChecksumDigest
    "__AI_BLOCK__"        = $AiBlock
}

$ScriptContent = $TemplateContent
foreach ($Pair in $Replacements.GetEnumerator()) {
    $ScriptContent = $ScriptContent.Replace($Pair.Key, $Pair.Value)
}

$OutputDir = Split-Path -Parent $OutputPath
if ($OutputDir -and -not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutputPath, $ScriptContent, $Utf8NoBom)

function Find-EngineBinary {
    if ($Mode -eq "host" -and $Ai -eq "none") {
        $Candidates = @("spring-dedicated.exe", "spring.exe", "spring-dedicated", "spring")
    } else {
        $Candidates = @("spring.exe", "spring-dedicated.exe", "spring", "spring-dedicated")
    }

    if (-not [string]::IsNullOrWhiteSpace($EngineDir)) {
        foreach ($Bin in $Candidates) {
            $Full = Join-Path $EngineDir $Bin
            if (Test-Path -LiteralPath $Full -PathType Leaf) { return $Full }
        }
        return $null
    }

    foreach ($Bin in $Candidates) {
        $Found = Get-Command $Bin -ErrorAction SilentlyContinue
        if ($Found) { return $Found.Source }
    }
    return $null
}

$EngineBin = Find-EngineBinary
$DefaultBinName = if ($Mode -eq "host" -and $Ai -eq "none") { "spring-dedicated.exe" } else { "spring.exe" }
$DisplayBin = if ($EngineBin) { $EngineBin } else { $DefaultBinName }

Write-Host "=== BAR-TR-Steampunk Maç Yapılandırması ==="
Write-Host "  Mod            : $Mode (IsHost=$IsHost)"
Write-Host "  Oyuncu         : $Player"
Write-Host "  Fraksiyon      : $FactionLabel | Rakip: $OpponentSide"
Write-Host "  Harita         : $Map"
Write-Host "  Adres / Port   : ${HostIp}:${Port} (UDP)"
Write-Host "  AI             : $Ai"
Write-Host "  Checksum       : $ChecksumShort"
Write-Host "  Startscript    : $OutputPath"
Write-Host "  Motor komutu   : $DisplayBin `"$OutputPath`""

if ($DryRun) {
    Write-Host "[DRY-RUN] Motor başlatılmadı. Startscript başarıyla üretildi."
    exit 0
}

if (-not $EngineBin) {
    Write-Error @"
[HATA] Recoil / Spring motor ikilisi (spring-dedicated.exe veya spring.exe) bulunamadı!
Çözüm önerileri:
  1. Beyond All Reason / Recoil motorunu kurun: https://www.beyondallreason.info/download
  2. Motor dizinini açıkça verin: -EngineDir "C:\tam\yol\recoil"
  3. Veya motor olmadan yalnızca startscript üretmek için -DryRun ekleyin.
"@
    exit 1
}

Write-Host "[BAŞLATILIYOR] $EngineBin `"$OutputPath`""
& $EngineBin $OutputPath
exit $LASTEXITCODE
