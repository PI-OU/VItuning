param(
    [switch]$Install,
    [switch]$Package,
    [string]$Version = "1.2",
    [string]$VodkaDir = ""
)

$ErrorActionPreference = "Stop"

$projDir = $PSScriptRoot
$outDir  = Join-Path $projDir "build"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

# Use an already initialized MSVC environment when running under GitHub Actions
# (ilammy/msvc-dev-cmd), otherwise locate vcvars64.bat for local Windows builds.
$clOnPath   = Get-Command cl.exe   -ErrorAction SilentlyContinue
$linkOnPath = Get-Command link.exe -ErrorAction SilentlyContinue
$rcOnPath   = Get-Command rc.exe   -ErrorAction SilentlyContinue
$msvcReady  = ($null -ne $clOnPath) -and ($null -ne $linkOnPath) -and ($null -ne $rcOnPath)
$vcvars = $null

if (-not $msvcReady) {
    $vcvarsCandidates = New-Object System.Collections.Generic.List[string]
    $knownCandidates = @(
        "$env:ProgramFiles\Microsoft Visual Studio\18\Enterprise\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\18\Professional\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\18\Insiders\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Enterprise\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Professional\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
    )
    foreach ($candidate in $knownCandidates) {
        if ($candidate) { $vcvarsCandidates.Add($candidate) }
    }

    $vswhereRoot = ${env:ProgramFiles(x86)}
    if (-not $vswhereRoot) { $vswhereRoot = $env:ProgramFiles }
    $vswhere = Join-Path $vswhereRoot "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $vsInstallations = & $vswhere -all -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
        foreach ($installation in $vsInstallations) {
            if ($installation) { $vcvarsCandidates.Add((Join-Path $installation "VC\Auxiliary\Build\vcvars64.bat")) }
        }
    }

    $vcvars = $vcvarsCandidates | Select-Object -Unique | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $vcvars) {
        throw "Could not find MSVC. Install Visual Studio Build Tools with Desktop development with C++, or run this script from an initialized x64 Native Tools prompt."
    }
    Write-Host "Using MSVC environment: $vcvars"
} else {
    Write-Host "Using the already initialized MSVC environment from PATH."
}

$outAsi = Join-Path $outDir "VItuning.asi"
$sdkInc = Join-Path $projDir "sdk\vise"
$srcDir = Join-Path $projDir "src"

$msvcBootstrap = if ($msvcReady) { "" } else { "call `"$vcvars`" >nul`r`nif errorlevel 1 exit /b 1" }
$cmd = @"
$msvcBootstrap
rc.exe /nologo /fo "$outDir\version.res" "$srcDir\version.rc"
if errorlevel 1 exit /b 1
cl.exe /nologo /std:c++20 /O2 /Oi /Ot /GL /Gw /Gy /DNDEBUG /MT /W4 /WX- /DNOMINMAX /I"$sdkInc" /I"$srcDir" /Fo"$outDir\\" /Fd"$outDir\vc.pdb" /c /EHa "$srcDir\gta6_seh.cpp"
if errorlevel 1 exit /b 1
cl.exe /nologo /std:c++20 /O2 /Oi /Ot /GL /Gw /Gy /DNDEBUG /MT /W4 /WX- /DNOMINMAX /I"$sdkInc" /I"$srcDir" /Fo"$outDir\\" /Fd"$outDir\vc.pdb" /c /EHsc "$srcDir\stance_engine.cpp" "$srcDir\ui_menu.cpp" "$srcDir\external_overlay.cpp" "$srcDir\plugin_main.cpp"
if errorlevel 1 exit /b 1
link.exe /nologo /DLL /MACHINE:X64 /LTCG /OPT:REF /OPT:ICF /OUT:"$outAsi" "$outDir\gta6_seh.obj" "$outDir\stance_engine.obj" "$outDir\ui_menu.obj" "$outDir\external_overlay.obj" "$outDir\plugin_main.obj" "$outDir\version.res" kernel32.lib user32.lib gdi32.lib
if errorlevel 1 exit /b 1
"@

$batPath = Join-Path $outDir "compile.cmd"
Set-Content -Path $batPath -Value $cmd -Encoding Ascii
& cmd.exe /c $batPath
if ($LASTEXITCODE -ne 0) {
    throw "Build failed with exit code $LASTEXITCODE"
}

Write-Host "Built successfully: $outAsi"

if ($Install) {
    $runnerDir    = if ($VodkaDir) { $VodkaDir } else { Join-Path $env:LOCALAPPDATA "VODKA" }
    $vodkaPlugins = Join-Path $runnerDir "plugins"
    if (-not (Test-Path $vodkaPlugins)) {
        throw "VODKA plugins directory not found: $vodkaPlugins"
    }
    foreach ($oldAsiName in @("VIStancer.asi", "VStancerVI.asi")) {
        $oldAsi = Join-Path $vodkaPlugins $oldAsiName
        if (Test-Path $oldAsi) { Remove-Item -Force $oldAsi }
    }
    $newIni = Join-Path $vodkaPlugins "VItuning.ini"
    if (-not (Test-Path $newIni)) {
        foreach ($oldIniName in @("VIStancer.ini", "VStancerVI.ini")) {
            $oldIni = Join-Path $vodkaPlugins $oldIniName
            if (Test-Path $oldIni) { Copy-Item -Force $oldIni $newIni; break }
        }
    }
    $newPreDir = Join-Path $vodkaPlugins "VItuning"
    $newPre = Join-Path $newPreDir "presets.ini"
    if (-not (Test-Path $newPre)) {
        foreach ($oldPreRel in @("VIStancer\presets.ini", "VStancerVI\presets.ini")) {
            $oldPre = Join-Path $vodkaPlugins $oldPreRel
            if (Test-Path $oldPre) {
                New-Item -ItemType Directory -Force -Path $newPreDir | Out-Null
                Copy-Item -Force $oldPre $newPre
                break
            }
        }
    }
    Copy-Item -Force $outAsi (Join-Path $vodkaPlugins "VItuning.asi")
    Write-Host "Installed to: $(Join-Path $vodkaPlugins 'VItuning.asi')"
}
if ($Package) {
    $pkgName    = "VItuning-v$Version-windows-x64"
    $relRoot    = Join-Path $projDir "release"
    $stageDir   = Join-Path $relRoot $pkgName
    $zipPath    = Join-Path $relRoot "$pkgName.zip"
    $distDir    = Join-Path $projDir "dist"

    if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir }
    if (Test-Path $zipPath)  { Remove-Item -Force $zipPath }

    New-Item -ItemType Directory -Force -Path (Join-Path $stageDir "plugins\VItuning") | Out-Null

    # Stage release binary, VISE 1.0+ package manifest, default configs, installer, and docs
    Copy-Item -Force (Join-Path $distDir "vise.mod.json")       (Join-Path $stageDir "vise.mod.json")
    Copy-Item -Force $outAsi                                    (Join-Path $stageDir "plugins\VItuning.asi")
    Copy-Item -Force (Join-Path $distDir "VItuning.ini")        (Join-Path $stageDir "plugins\VItuning.ini")
    Copy-Item -Force (Join-Path $distDir "presets.ini")          (Join-Path $stageDir "plugins\VItuning\presets.ini")
    Copy-Item -Force (Join-Path $distDir "Install-VItuning.ps1") (Join-Path $stageDir "Install-VItuning.ps1")
    Copy-Item -Force (Join-Path $distDir "Install-VItuning.cmd") (Join-Path $stageDir "Install-VItuning.cmd")
    Copy-Item -Force (Join-Path $projDir "README.md")           (Join-Path $stageDir "README.md")
    Copy-Item -Force (Join-Path $projDir "CHANGELOG.md")        (Join-Path $stageDir "CHANGELOG.md")
    Copy-Item -Force (Join-Path $projDir "LICENSE.txt")         (Join-Path $stageDir "LICENSE.txt")

    # Generate SHA256SUMS.txt covering every staged file
    $files = Get-ChildItem -Path $stageDir -Recurse -File | Sort-Object FullName
    $sumLines = New-Object System.Collections.Generic.List[string]
    $sumLines.Add("# VItuning v$Version (windows-x64) custom build by PIOU, based on VIStancer by Bepsi - SHA-256 Checksums")
    foreach ($f in $files) {
        $hash = (Get-FileHash -Algorithm SHA256 -Path $f.FullName).Hash.ToLowerInvariant()
        $rel  = $f.FullName.Substring($stageDir.Length + 1).Replace('\', '/')
        $sumLines.Add("$hash  $rel")
    }
    Set-Content -Path (Join-Path $stageDir "SHA256SUMS.txt") -Value $sumLines -Encoding Ascii

    # Create final distribution ZIP
    Compress-Archive -Path "$stageDir\*" -DestinationPath $zipPath -CompressionLevel Optimal
    $zipSize = (Get-Item $zipPath).Length
    Write-Host "Packaged release folder: $stageDir"
    Write-Host "Packaged release ZIP:    $zipPath ($zipSize bytes)"
}
