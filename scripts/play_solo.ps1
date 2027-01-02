<#
.SYNOPSIS
    BAR-TR-Steampunk çevrimdışı Tek Oyunculu (Yapay Zekâya Karşı) başlatıcısı.
.DESCRIPTION
    Oyun motorunu (spring.exe) otomatik bulur, Türkçe taraf/YZ/harita menüsü
    sunar, startscript_solo.txt üretir ve oyunu doğrudan başlatır.
    Lisans: GPL-2.0-or-later
#>
[CmdletBinding()]
param(
    [string]$Player = "Komutan",
    [string]$Faction = "",
    [string]$Ai = "",
    [string]$Map = "",
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA "bar-tr-steampunk"),
    [string]$Engine = "",
    [switch]$NonInteractive,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$AppName = "BAR-TR-Steampunk"
$GameType = "BAR-TR-Steampunk 0.1.0-mvp"

function Find-RecoilEngine {
    param([string]$Explicit)
    if ($Explicit) { return $Explicit }

    $fromPath = Get-Command spring.exe -ErrorAction SilentlyContinue
    if ($fromPath) { return $fromPath.Source }

    $patterns = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Beyond-All-Reason\data\engine\*\spring.exe"),
        (Join-Path $env:LOCALAPPDATA "Beyond All Reason\engine\*\spring.exe"),
        (Join-Path $DataDir "engine\*\spring.exe")
    )
    foreach ($pat in $patterns) {
        $hits = Get-ChildItem -Path $pat -ErrorAction SilentlyContinue | Sort-Object FullName -Descending
        if ($hits) { return $hits[0].FullName }
    }
    return $null
}

function Ensure-LocaleSettings {
    param([string]$CfgPath)
    $parent = Split-Path -Parent $CfgPath
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $lines = if (Test-Path $CfgPath) { Get-Content -Path $CfgPath -Encoding UTF8 } else { @() }
    $defaults = [ordered]@{
        "language" = "tr"
        "language_english_unit_names" = "0"
    }
    $found = @{}
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        $matched = $false
        foreach ($k in $defaults.Keys) {
            if ($line -match "^\s*$k\s*=") {
                $matched = $true
                if (-not $found.ContainsKey($k)) {
                    $out.Add("$k = $($defaults[$k])")
                    $found[$k] = $true
                }
                break
            }
        }
        if (-not $matched) { $out.Add($line) }
    }
    foreach ($k in $defaults.Keys) {
        if (-not $found.ContainsKey($k)) { $out.Add("$k = $($defaults[$k])") }
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($CfgPath, $out, $utf8NoBom)
}

if (-not $NonInteractive -and (-not $Faction -or -not $Ai -or -not $Map)) {
    Write-Host "==========================================" -ForegroundColor Yellow
    Write-Host "  $AppName — Tek Oyunculu" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Yellow

    if (-not $Faction) {
        Write-Host "`nTarafını seç:"
        Write-Host "  1) Türkler (Bakır / Turkuaz)"
        Write-Host "  2) Siyonistler (Pirinç / Altın)"
        $c = Read-Host "Seçim [1]"
        $Faction = if ($c -eq "2") { "siyonistler" } else { "turkler" }
    }

    if (-not $Ai) {
        Write-Host "`nYapay zekâ zorluğu:"
        Write-Host "  1) Kolay (SimpleDefenderAI)"
        Write-Host "  2) Orta (SimpleAI)"
        Write-Host "  3) Zor (BARb)"
        Write-Host "  4) Eğitim / Pasif (NullAI)"
        $c = Read-Host "Seçim [1]"
        switch ($c) {
            "2" { $Ai = "SimpleAI" }
            "3" { $Ai = "BARb" }
            "4" { $Ai = "NullAI" }
            default { $Ai = "SimpleDefenderAI" }
        }
    }

    if (-not $Map) {
        $c = Read-Host "`nHarita adı [Red Comet Remake 1.8]"
        $Map = if ($c) { $c } else { "Red Comet Remake 1.8" }
    }
}

if (-not $Faction) { $Faction = "turkler" }
if (-not $Ai) { $Ai = "SimpleDefenderAI" }
if (-not $Map) { $Map = "Red Comet Remake 1.8" }

switch ($Faction.ToLowerInvariant()) {
    { $_ -in @("turkler", "türkler", "arm", "armada") } {
        $PlayerSide = "Armada"; $PlayerLabel = "Türkler"
        $OpponentSide = "Cortex"; $OpponentLabel = "Siyonistler"
    }
    { $_ -in @("siyonistler", "cor", "cortex") } {
        $PlayerSide = "Cortex"; $PlayerLabel = "Siyonistler"
        $OpponentSide = "Armada"; $OpponentLabel = "Türkler"
    }
    default { throw "HATA: Geçersiz fraksiyon: $Faction (turkler | siyonistler kullanın)" }
}

$EngineBin = Find-RecoilEngine -Explicit $Engine
if (-not $EngineBin) { $EngineBin = "spring.exe" }
$StartScript = Join-Path $DataDir "startscript_solo.txt"

$ScriptBody = @"
[Game]
{
	GameType=$GameType;
	Mapname=$Map;
	HostIP=127.0.0.1;
	HostPort=8452;
	IsHost=1;
	MyPlayerName=$Player;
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
		Name=$Player;
		Team=0;
		Spectator=0;
		CountryCode=TR;
	}

	[team0]
	{
		TeamLeader=0;
		AllyTeam=0;
		Side=$PlayerSide;
		Handicap=0;
		RgbColor=0.722 0.451 0.200;
	}

	[team1]
	{
		TeamLeader=0;
		AllyTeam=1;
		Side=$OpponentSide;
		Handicap=0;
		RgbColor=0.773 0.627 0.349;
	}

	[ai1]
	{
		Host=0;
		IsFromDemo=0;
		Name=$Ai(1);
		ShortName=$Ai;
		Team=1;
		Version=<not-versioned>;
	}
}
"@

Write-Host "=== $AppName Tek Oyunculu Yapılandırması ===" -ForegroundColor Cyan
Write-Host "  Oyuncu      : $Player"
Write-Host "  Taraf       : $PlayerLabel ($PlayerSide) | Rakip (YZ): $OpponentLabel ($OpponentSide)"
Write-Host "  Yapay Zekâ  : $Ai"
Write-Host "  Harita      : $Map"
Write-Host "  Veri dizini : $DataDir"
Write-Host "  Motor       : $EngineBin"
Write-Host "  Startscript : $StartScript"

if ($DryRun) {
    Write-Host "[DRY-RUN] Komut: `"$EngineBin`" --isolation --write-dir `"$DataDir`" `"$StartScript`""
    return
}

if (-not (Test-Path $EngineBin)) {
    throw "HATA: Recoil/Spring motoru bulunamadı ($EngineBin). Beyond All Reason kurun veya -Engine <yol> belirtin."
}

New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
Ensure-LocaleSettings -CfgPath (Join-Path $DataDir "springsettings.cfg")
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($StartScript, $ScriptBody, $utf8NoBom)

& $EngineBin --isolation --write-dir $DataDir $StartScript
