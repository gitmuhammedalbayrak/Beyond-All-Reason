<#
.SYNOPSIS
    BAR-TR-Steampunk kullanıcı seviyesi Windows kurucusu.
.DESCRIPTION
    Paketi kullanıcı dizinine (%LOCALAPPDATA%\bar-tr-steampunk) kurar,
    isteğe bağlı SHA-256 doğrulaması yapar, springsettings.cfg içinde
    language = tr ayarını günceller ve Masaüstü / Başlat Menüsü kısayollarını oluşturur.
    Lisans: GPL-2.0-or-later
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "bar-tr-steampunk"),
    [string]$PackagePath = "",
    [string]$Sha256 = "",
    [switch]$Uninstall,
    [switch]$Purge,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$AppName = "BAR-TR-Steampunk"
$PkgSlug = "bar-tr-steampunk"
$GamesDir = Join-Path $InstallDir "games"
$SettingsFile = Join-Path $InstallDir "springsettings.cfg"
$DesktopLnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "$AppName.lnk"
$StartMenuDir = Join-Path ([Environment]::GetFolderPath("Programs")) $AppName
$StartMenuLnk = Join-Path $StartMenuDir "$AppName.lnk"
$StartMenuMpLnk = Join-Path $StartMenuDir "$AppName (Multiplayer).lnk"
$LauncherDest = Join-Path $InstallDir "host_match.ps1"
$SoloDest = Join-Path $InstallDir "play_solo.ps1"

function Update-SpringSettings {
    param([string]$Path)
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $lines = @()
    if (Test-Path $Path) {
        $lines = Get-Content -Path $Path -Encoding UTF8
    }
    $defaults = [ordered]@{
        "language" = "tr"
        "language_english_unit_names" = "0"
    }
    $found = @{}
    $outLines = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        $matched = $false
        foreach ($key in $defaults.Keys) {
            if ($line -match "^\s*$key\s*=") {
                $matched = $true
                if (-not $found.ContainsKey($key)) {
                    $outLines.Add("$key = $($defaults[$key])")
                    $found[$key] = $true
                }
                break
            }
        }
        if (-not $matched) {
            $outLines.Add($line)
        }
    }
    foreach ($key in $defaults.Keys) {
        if (-not $found.ContainsKey($key)) {
            $outLines.Add("$key = $($defaults[$key])")
        }
    }
    Set-Content -Path $Path -Value $outLines -Encoding UTF8
}

function Verify-Sha256Hash {
    param(
        [string]$FilePath,
        [string]$ExpectedOrFile
    )
    $actual = (Get-FileHash -Path $FilePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $baseName = [System.IO.Path]::GetFileName($FilePath)
    $expected = ""

    if (Test-Path -Path $ExpectedOrFile -PathType Leaf) {
        foreach ($line in (Get-Content -Path $ExpectedOrFile)) {
            if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
                $entryHash = $matches[1].ToLowerInvariant()
                $entryName = [System.IO.Path]::GetFileName($matches[2])
                if ($entryName -eq $baseName) {
                    $expected = $entryHash
                    break
                }
            }
        }
        if (-not $expected) {
            throw "HATA: '$ExpectedOrFile' içinde '$baseName' için SHA-256 kaydı bulunamadı."
        }
    }
    else {
        $expected = $ExpectedOrFile.Trim().ToLowerInvariant()
    }

    if ($actual -ne $expected) {
        throw "HATA: SHA-256 doğrulaması başarısız!`n  Beklenen: $expected`n  Bulunan : $actual"
    }
    Write-Host "[OK] SHA-256 doğrulandı ($baseName): $actual" -ForegroundColor Green
}

function New-Shortcut {
    param(
        [string]$ShortcutPath,
        [string]$TargetPath,
        [string]$Arguments,
        [string]$WorkingDirectory,
        [string]$Description
    )
    $parent = Split-Path -Parent $ShortcutPath
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $TargetPath
    $shortcut.Arguments = $Arguments
    $shortcut.WorkingDirectory = $WorkingDirectory
    $shortcut.Description = $Description
    $shortcut.Save()
}

if ($Uninstall) {
    Write-Host "=== $AppName Kaldırma ===" -ForegroundColor Cyan
    if ($DryRun) {
        Write-Host "[dry-run] Kaldırılacak: $DesktopLnk"
        Write-Host "[dry-run] Kaldırılacak: $StartMenuDir"
        Write-Host "[dry-run] Kaldırılacak: $GamesDir\$PkgSlug*.sdz / $PkgSlug.sdd"
        Write-Host "[dry-run] Kaldırılacak: $LauncherDest"
        if ($Purge) {
            Write-Host "[dry-run] --Purge nedeniyle tüm dizin silinecek: $InstallDir"
        }
        return
    }
    if (Test-Path $DesktopLnk) { Remove-Item -Path $DesktopLnk -Force }
    if (Test-Path $StartMenuDir) { Remove-Item -Path $StartMenuDir -Recurse -Force }
    if (Test-Path $GamesDir) {
        Get-ChildItem -Path $GamesDir -Filter "$PkgSlug*.sdz" -ErrorAction SilentlyContinue | Remove-Item -Force
        $sddTarget = Join-Path $GamesDir "$PkgSlug.sdd"
        if (Test-Path $sddTarget) { Remove-Item -Path $sddTarget -Recurse -Force }
    }
    if (Test-Path $LauncherDest) { Remove-Item -Path $LauncherDest -Force }
    if ($Purge -and (Test-Path $InstallDir)) {
        Remove-Item -Path $InstallDir -Recurse -Force
        Write-Host "[OK] Veri dizini tamamen silindi: $InstallDir" -ForegroundColor Green
    }
    else {
        Write-Host "[OK] Paket ve kısayollar kaldırıldı (ayarlar korundu; tam silmek için -Purge kullanın)." -ForegroundColor Green
    }
    return
}

if (-not $PackagePath) {
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $candidates = @(
        (Get-ChildItem -Path $scriptDir -Filter "$PkgSlug-*.sdz" -ErrorAction SilentlyContinue),
        (Get-ChildItem -Path (Get-Location) -Filter "$PkgSlug-*.sdz" -ErrorAction SilentlyContinue),
        (Get-ChildItem -Path (Join-Path (Get-Location) "dist") -Filter "$PkgSlug-*.sdz" -ErrorAction SilentlyContinue)
    ) | Where-Object { $_ } | Select-Object -First 1
    if ($candidates) {
        $PackagePath = $candidates.FullName
    }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$launcherSrc = @(
    (Join-Path $scriptDir "multiplayer\host_match.ps1"),
    (Join-Path $scriptDir "host_match.ps1"),
    (Join-Path $scriptDir "..\..\scripts\host_match.ps1")
) | Where-Object { Test-Path $_ } | Select-Object -First 1

Write-Host "=== $AppName Windows Kurucusu ===" -ForegroundColor Cyan
Write-Host "Kurulum dizini : $InstallDir"
Write-Host "Oyun dizini    : $GamesDir"
Write-Host "Ayar dosyası   : $SettingsFile"
Write-Host "Paket yolu     : $(if ($PackagePath) { $PackagePath } else { '(belirtilmedi)' })"

if ($DryRun) {
    Write-Host "[dry-run] Dizin oluşturulacak: $GamesDir"
    if ($Sha256) { Write-Host "[dry-run] SHA-256 doğrulaması yapılacak: $Sha256" }
    if ($PackagePath) { Write-Host "[dry-run] Kurulacak: $PackagePath -> $GamesDir" }
    Write-Host "[dry-run] Güncellenecek: $SettingsFile (language = tr)"
    Write-Host "[dry-run] Kısayollar oluşturulacak: $DesktopLnk, $StartMenuLnk"
    return
}

if (-not $PackagePath -or -not (Test-Path $PackagePath)) {
    throw "HATA: Geçerli bir .sdz veya .sdd paketi bulunamadı. -PackagePath parametresini belirtin."
}

New-Item -ItemType Directory -Path $GamesDir -Force | Out-Null

if (Test-Path -Path $PackagePath -PathType Container) {
    $modinfo = Join-Path $PackagePath "modinfo.lua"
    if (-not (Test-Path $modinfo)) {
        throw "HATA: Geçerli bir .sdd dizini değil (modinfo.lua eksik): $PackagePath"
    }
    $destSdd = Join-Path $GamesDir "$PkgSlug.sdd"
    if (Test-Path $destSdd) { Remove-Item -Path $destSdd -Recurse -Force }
    Copy-Item -Path $PackagePath -Destination $destSdd -Recurse -Force
    Write-Host "[OK] .sdd dizini kuruldu: $destSdd" -ForegroundColor Green
}
else {
    if ($Sha256) {
        Verify-Sha256Hash -FilePath $PackagePath -ExpectedOrFile $Sha256
    }
    Get-ChildItem -Path $GamesDir -Filter "$PkgSlug*.sdz" -ErrorAction SilentlyContinue | Remove-Item -Force
    $destSdz = Join-Path $GamesDir ([System.IO.Path]::GetFileName($PackagePath))
    Copy-Item -Path $PackagePath -Destination $destSdz -Force
    Write-Host "[OK] .sdz paketi kuruldu: $destSdz" -ForegroundColor Green
}

Update-SpringSettings -Path $SettingsFile
Write-Host "[OK] Türkçe dil ayarı uygulandı (language = tr): $SettingsFile" -ForegroundColor Green

$soloSrc = @(
    (Join-Path $scriptDir "play_solo.ps1"),
    (Join-Path $scriptDir "..\..\scripts\play_solo.ps1")
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if ($launcherSrc) {
    Copy-Item -Path $launcherSrc -Destination $LauncherDest -Force
}

$mpSrc = @(
    (Join-Path $scriptDir "multiplayer"),
    (Join-Path $scriptDir "..\..\multiplayer")
) | Where-Object { Test-Path $_ -PathType Container } | Select-Object -First 1
if ($mpSrc) {
    $mpDest = Join-Path $InstallDir "multiplayer"
    if (Test-Path $mpDest) { Remove-Item -Path $mpDest -Recurse -Force }
    Copy-Item -Path $mpSrc -Destination $mpDest -Recurse -Force
}

if ($soloSrc) {
    Copy-Item -Path $soloSrc -Destination $SoloDest -Force
    $shortcutTarget = "powershell.exe"
    $shortcutArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$SoloDest`""
}
elseif ($launcherSrc) {
    $shortcutTarget = "powershell.exe"
    $shortcutArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$LauncherDest`""
}
else {
    $shortcutTarget = "explorer.exe"
    $shortcutArgs = "`"$InstallDir`""
    Write-Host "NOT: başlatıcı betik bulunamadı; kısayol kurulum dizinini açacak." -ForegroundColor Yellow
}

New-Shortcut -ShortcutPath $DesktopLnk -TargetPath $shortcutTarget -Arguments $shortcutArgs -WorkingDirectory $InstallDir -Description "$AppName — Tek Oyunculu (Türkçe Steampunk)"
New-Shortcut -ShortcutPath $StartMenuLnk -TargetPath $shortcutTarget -Arguments $shortcutArgs -WorkingDirectory $InstallDir -Description "$AppName — Tek Oyunculu (Türkçe Steampunk)"
if ($launcherSrc) {
    New-Shortcut -ShortcutPath $StartMenuMpLnk -TargetPath "powershell.exe" -Arguments "-NoProfile -ExecutionPolicy Bypass -File `"$LauncherDest`"" -WorkingDirectory $InstallDir -Description "$AppName — LAN/IP Multiplayer"
}

Write-Host "[OK] Masaüstü ve Başlat Menüsü kısayolları oluşturuldu." -ForegroundColor Green
Write-Host "NOT: Bu paket Recoil Engine ikili dosyalarını içermez; uyumlu motoru ayrıca kurunuz." -ForegroundColor Yellow
Write-Host "Kurulum tamamlandı!" -ForegroundColor Cyan
