param(
    [string]$TargetDir = "",
    [switch]$Uninstall,
    [switch]$RemoveData
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "============================================================" -ForegroundColor Magenta
Write-Host "  VItuning v1.2 Installer  |  Custom build by PIOU" -ForegroundColor Cyan
Write-Host "  GTA VI 1.0.2.1 / VI Script Extender (VISE) / VODKA" -ForegroundColor Gray
Write-Host "  Based on VIStancer by Bepsi; not affiliated with the original VStancer team" -ForegroundColor DarkGray
Write-Host "============================================================" -ForegroundColor Magenta
Write-Host ""

function Resolve-RunnerDir([string]$ExplicitDir) {
    if ($ExplicitDir) {
        return $ExplicitDir.Trim('"')
    }

    # 1. Check standard VODKA install path
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:LOCALAPPDATA) {
        $candidates.Add((Join-Path $env:LOCALAPPDATA "VODKA"))
    }
    # 2. Check VODKA launcher-config.json if present
    if ($env:APPDATA) {
        $cfgPath = Join-Path $env:APPDATA "app.skuza.vodka\launcher-config.json"
        if (Test-Path $cfgPath) {
            try {
                $cfg = Get-Content -Raw $cfgPath | ConvertFrom-Json
                foreach ($prop in @("runnerDir", "vodkaDir", "installDir", "runner_dir")) {
                    $val = $cfg.$prop
                    if ($val -and (Test-Path $val)) {
                        $candidates.Add([string]$val)
                    }
                }
            } catch {}
        }
    }

    foreach ($c in $candidates) {
        if ((Test-Path (Join-Path $c "vise_core.dll")) -or (Test-Path (Join-Path $c "plugins"))) {
            return $c
        }
    }

    # Prompt user if auto-detection did not find VODKA/VISE
    Write-Host "Could not auto-detect your VODKA / VISE runner directory." -ForegroundColor Yellow
    $inputDir = Read-Host "Enter full path to your VODKA or VISE folder (e.g. C:\Users\You\AppData\Local\VODKA)"
    return $inputDir.Trim('"')
}

$runnerDir = Resolve-RunnerDir $TargetDir
if (-not $runnerDir -or -not (Test-Path $runnerDir)) {
    throw "Runner directory not found: $runnerDir"
}

$pluginsDir = Join-Path $runnerDir "plugins"
$pkgPlugins = Join-Path $PSScriptRoot "plugins"

if ($Uninstall) {
    $removed = $false
    foreach ($f in @("VItuning.asi", "VIStancer.asi", "VStancerVI.asi")) {
        $p = Join-Path $pluginsDir $f
        if (Test-Path $p) {
            Remove-Item -Force $p
            Write-Host "[OK] Removed $p" -ForegroundColor Green
            $removed = $true
        }
    }
    if ($RemoveData) {
        foreach ($f in @("VItuning.ini", "VItuning", "VIStancer.ini", "VIStancer")) {
            $p = Join-Path $pluginsDir $f
            if (Test-Path $p) {
                Remove-Item -Recurse -Force $p
                Write-Host "[OK] Removed data $p" -ForegroundColor Green
            }
        }
    } else {
        Write-Host "[INFO] Preserved your VItuning.ini and saved presets (pass -RemoveData to delete them)." -ForegroundColor Cyan
    }
    if (-not $removed) {
        Write-Host "[INFO] VItuning.asi was not installed in $pluginsDir." -ForegroundColor Yellow
    }
    exit 0
}

# Verify VISE is installed in target runner directory
$viseCore = Join-Path $runnerDir "vise_core.dll"
if (-not (Test-Path $viseCore)) {
    Write-Host "[WARN] vise_core.dll was not found in: $runnerDir" -ForegroundColor Yellow
    Write-Host "       VItuning requires VI Script Extender (VISE) 0.9.7+ installed in your runner." -ForegroundColor Yellow
}

$srcAsi = Join-Path $pkgPlugins "VItuning.asi"
if (-not (Test-Path $srcAsi)) {
    throw "Package is missing plugins\VItuning.asi next to this installer."
}

New-Item -ItemType Directory -Force -Path $pluginsDir | Out-Null

# Remove the previous plugin filenames during upgrade so only one copy loads.
foreach ($oldAsiName in @("VIStancer.asi", "VStancerVI.asi")) {
    $oldAsi = Join-Path $pluginsDir $oldAsiName
    if (Test-Path $oldAsi) { Remove-Item -Force $oldAsi; Write-Host "[OK] Removed old $oldAsiName" -ForegroundColor Green }
}

# Install plugin binary (friendly error if GTA VI / VODKA is currently running)
$dstAsi = Join-Path $pluginsDir "VItuning.asi"
try {
    Copy-Item -Force $srcAsi $dstAsi
} catch [System.IO.IOException] {
    Write-Host "[ERROR] Cannot overwrite $dstAsi because it is in use." -ForegroundColor Red
    Write-Host "        Please close GTA VI / VODKA first, then re-run Install-VItuning.cmd." -ForegroundColor Yellow
    exit 1
}
Write-Host "[OK] Installed $dstAsi" -ForegroundColor Green

# Install default config (preserve existing or migrate legacy VStancerVI.ini)
$dstIni    = Join-Path $pluginsDir "VItuning.ini"
$oldIniNames = @("VIStancer.ini", "VStancerVI.ini")
$srcIni    = Join-Path $pkgPlugins "VItuning.ini"
if (Test-Path $dstIni) {
    Write-Host "[OK] Kept existing $dstIni" -ForegroundColor Cyan
} else {
    $migrated = $false
    foreach ($oldIniName in $oldIniNames) {
        $oldIni = Join-Path $pluginsDir $oldIniName
        if (Test-Path $oldIni) { Copy-Item -Force $oldIni $dstIni; Write-Host "[OK] Migrated $oldIniName to $dstIni" -ForegroundColor Green; $migrated = $true; break }
    }
    if (-not $migrated -and (Test-Path $srcIni)) {
        Copy-Item -Force $srcIni $dstIni
        Write-Host "[OK] Installed default config $dstIni" -ForegroundColor Green
    }
}

# Install starter presets.ini (preserve existing or migrate legacy VStancerVI\presets.ini)
$dstDataDir = Join-Path $pluginsDir "VItuning"
$dstPresets = Join-Path $dstDataDir "presets.ini"
$oldPresetPaths = @("VIStancer\presets.ini", "VStancerVI\presets.ini")
$srcPresets = Join-Path $pkgPlugins "VItuning\presets.ini"
New-Item -ItemType Directory -Force -Path $dstDataDir | Out-Null
if (Test-Path $dstPresets) {
    Write-Host "[OK] Kept existing saved presets $dstPresets" -ForegroundColor Cyan
} else {
    $migratedPresets = $false
    foreach ($oldPresetPath in $oldPresetPaths) {
        $oldPresets = Join-Path $pluginsDir $oldPresetPath
        if (Test-Path $oldPresets) { Copy-Item -Force $oldPresets $dstPresets; Write-Host "[OK] Migrated saved presets from $oldPresetPath" -ForegroundColor Green; $migratedPresets = $true; break }
    }
    if (-not $migratedPresets -and (Test-Path $srcPresets)) {
        Copy-Item -Force $srcPresets $dstPresets
        Write-Host "[OK] Installed starter presets file $dstPresets" -ForegroundColor Green
    }
}

# Verify VISE configuration presence (external Frame-Gen-safe overlay works regardless of enable_overlay)
$viseIni = Join-Path $runnerDir "vise.ini"
if (Test-Path $viseIni) {
    Write-Host "[OK] VISE configuration detected ($viseIni) — Frame-Gen safe external overlay ready" -ForegroundColor Green
}

Write-Host ""
Write-Host "Installation complete!" -ForegroundColor Green
Write-Host "Launch GTA VI through VODKA (Mods -> VISE enabled), enter a vehicle," -ForegroundColor White
Write-Host "and press Ctrl + [ (or LB/L1 + D-Pad Down) to open VItuning." -ForegroundColor White
Write-Host ""
