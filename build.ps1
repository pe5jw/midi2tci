#Requires -Version 5.1
<#
.SYNOPSIS
    Bouwt midi2tci.exe lokaal vanuit de patches in deze repo.

.DESCRIPTION
    Werkt los van GitHub. Verwacht broncode in $WorkDir\src\midi2tci en
    $WorkDir\src\tci-patched. Als die er niet zijn, worden ze gekloond.
    Past de patches uit .\patches\ toe, controleert toolchain en bouwt.
    Doet GEEN commit, push, branch of release. Voor dat gebruik github.ps1.

.PARAMETER OutputDir
    Map waar midi2tci.exe komt. Standaard: .\bin

.PARAMETER WorkDir
    Map voor broncode-clones. Standaard: .\src

.PARAMETER SkipPatches
    Sla het patch-toepassen over.
#>
param(
    [string]$OutputDir = ".\bin",
    [string]$WorkDir   = ".\src",
    [switch]$SkipPatches
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $SCRIPT_DIR "common.ps1")

$MIDI2TCI_REPO = "https://github.com/ftl/midi2tci.git"
$TCI_REPO      = "https://github.com/ftl/tci.git"
$TCI_TAG       = "v0.3.1"
$MINGW_BIN     = "C:\msys64\mingw64\bin"
$MINGW_INC     = "C:\msys64\mingw64\include"
$MINGW_LIB     = "C:\msys64\mingw64\lib"

$VERSION = Get-VersionFromFile $SCRIPT_DIR

Write-Host ""
Write-Host "=== midi2tci build $VERSION ===" -ForegroundColor White

# Stap 1 - Toolchain
Write-Step "Stap 1 / 5 - Toolchain controleren"
$gitExe = Require-Tool "git"
$goExe  = Require-Tool "go"
Write-OK "git : $gitExe"
Write-OK "go  : $goExe"
if (-not (Test-Path (Join-Path $MINGW_BIN "gcc.exe"))) {
    Write-Err "GCC niet gevonden op $MINGW_BIN"
    Write-Info "Voer setup.ps1 uit om MSYS2 + MinGW te installeren."
    throw "ontbrekende toolchain"
}
if (-not (Test-Path (Join-Path $MINGW_LIB "librtmidi.a"))) {
    Write-Err "rtmidi library niet gevonden in $MINGW_LIB"
    throw "ontbrekende library"
}
Write-OK "gcc, rtmidi aanwezig"

# Stap 2 - Broncode
Write-Step "Stap 2 / 5 - Broncode klaarzetten"
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null }
$WorkDirAbs  = (Resolve-Path $WorkDir).Path
$midi2tciDir = Join-Path $WorkDirAbs "midi2tci"
$tciDir      = Join-Path $WorkDirAbs "tci-patched"

if (Test-Path (Join-Path $midi2tciDir ".git")) {
    Write-Skip "midi2tci broncode al aanwezig"
} else {
    $r = Invoke-Proc $gitExe @("clone", $MIDI2TCI_REPO, $midi2tciDir)
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "clone mislukt" }
    Write-OK "midi2tci gekloond"
}

if (Test-Path (Join-Path $tciDir ".git")) {
    Invoke-Proc $gitExe @("fetch", "--tags") $tciDir | Out-Null
    Invoke-Proc $gitExe @("checkout", $TCI_TAG) $tciDir | Out-Null
    Write-OK "tci op $TCI_TAG"
} else {
    $r = Invoke-Proc $gitExe @("clone", "--depth", "1", "--branch", $TCI_TAG, $TCI_REPO, $tciDir)
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "clone tci mislukt" }
    Write-OK "tci gekloond"
}

# Stap 3 - Patches
Write-Step "Stap 3 / 5 - Patches toepassen"
if ($SkipPatches) {
    Write-Skip "Patches overgeslagen (-SkipPatches)"
} else {
    $patchDir = Join-Path $SCRIPT_DIR "patches"
    $jobs = @(
        @{ Patch = (Join-Path $patchDir "tci-notify-fix.patch"); Dir = $tciDir;      Name = "tci-notify-fix" }
        @{ Patch = (Join-Path $patchDir "midi2tci.patch");        Dir = $midi2tciDir; Name = "midi2tci"        }
    )
    foreach ($job in $jobs) {
        if (-not (Test-Path $job.Patch)) { Write-Warn "patch niet gevonden: $($job.Patch)"; continue }
        $check = Invoke-Proc $gitExe @("apply", "--check", $job.Patch) $job.Dir
        if ($check.ExitCode -eq 0) {
            $apply = Invoke-Proc $gitExe @("apply", $job.Patch) $job.Dir
            if ($apply.ExitCode -eq 0) { Write-OK "patch toegepast: $($job.Name)" }
            else { Write-Err $apply.Stderr; throw "patch toepassen mislukt: $($job.Name)" }
        } else {
            $rev = Invoke-Proc $gitExe @("apply", "--check", "--reverse", $job.Patch) $job.Dir
            if ($rev.ExitCode -eq 0) { Write-Skip "patch al toegepast: $($job.Name)" }
            else { Write-Warn "patch overgeslagen (conflict): $($job.Name)" }
        }
    }
}

# Stap 4 - go.mod replace
Write-Step "Stap 4 / 5 - go.mod replace"
$r = Invoke-Proc $goExe @("mod", "edit", "-replace", "github.com/ftl/tci=$tciDir") $midi2tciDir
if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "go mod edit mislukt" }
Write-OK "replace directive ingesteld"

# Stap 5 - Bouwen
Write-Step "Stap 5 / 5 - Compileren"
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null }
$outputExe = Join-Path (Resolve-Path $OutputDir).Path "midi2tci.exe"

$env:PATH = "$MINGW_BIN;" + $env:PATH
$buildEnv = @{
    CGO_ENABLED = "1"
    CC          = Join-Path $MINGW_BIN "gcc.exe"
    CXX         = Join-Path $MINGW_BIN "g++.exe"
    CGO_CFLAGS  = "-I$MINGW_INC"
    CGO_LDFLAGS = "-L$MINGW_LIB -static-libgcc -static-libstdc++"
    PATH        = "$MINGW_BIN;" + $env:PATH
}
$ldflags = "-X github.com/ftl/midi2tci/cmd.version=$VERSION"

Write-Info "go build met versie $VERSION..."
$r = Invoke-Proc $goExe @("build", "-v", "-ldflags", $ldflags, "-o", $outputExe, ".") $midi2tciDir $buildEnv

if ($r.ExitCode -ne 0) {
    Write-Warn "statisch mislukt, probeer dynamisch..."
    $buildEnv2 = $buildEnv.Clone()
    $buildEnv2["CGO_LDFLAGS"] = "-L$MINGW_LIB"
    $r2 = Invoke-Proc $goExe @("build", "-v", "-ldflags", $ldflags, "-o", $outputExe, ".") $midi2tciDir $buildEnv2
    if ($r2.ExitCode -ne 0) {
        Write-Err "build mislukt:"
        ($r2.Stdout + $r2.Stderr) -split "`n" | Where-Object { $_ -match "error:" } | Select-Object -Last 20 | ForEach-Object { Write-Host "      $_" -ForegroundColor Red }
        throw "build mislukt"
    }
    Write-OK "gecompileerd (dynamisch): $outputExe"
    foreach ($dll in @("librtmidi.dll","libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll")) {
        $src = Join-Path $MINGW_BIN $dll
        if (Test-Path $src) { Copy-Item $src (Split-Path $outputExe) -Force; Write-Info "DLL: $dll" }
    }
} else {
    Write-OK "gecompileerd (statisch): $outputExe"
}

$binDir = Split-Path $outputExe
$gui = Join-Path $SCRIPT_DIR "midi2tci-config-gui.html"
if (Test-Path $gui) { Copy-Item $gui $binDir -Force; Write-OK "configurator gekopieerd" }
$cfg = Join-Path $binDir "config.json"
if (-not (Test-Path $cfg)) {
    $ex = Join-Path $SCRIPT_DIR "config.example.json"
    if (Test-Path $ex) { Copy-Item $ex $cfg; Write-OK "voorbeeld config geplaatst" }
}

Write-Host ""
Write-Host "=== Build geslaagd! ===" -ForegroundColor Green
Write-Host "  Versie       : $VERSION"
Write-Host "  Uitvoerbaar  : $outputExe"
Write-Host "  Configurator : $binDir\midi2tci-config-gui.html"
Write-Host ""
