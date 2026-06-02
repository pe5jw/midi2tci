#Requires -Version 5.1
<#
.SYNOPSIS
    Bouwt midi2tci vanuit de broncode.
    Vereisten: Go, Git, MSYS2 + MinGW-w64 + rtmidi (zie Install-Midi2TCI.ps1)
.PARAMETER OutputDir
    Map waar midi2tci.exe gebouwd wordt. Standaard: .\bin
#>
param([string]$OutputDir = ".\bin")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$MIDI2TCI_REPO = "https://github.com/ftl/midi2tci.git"
$TCI_REPO      = "https://github.com/ftl/tci.git"
$TCI_TAG       = "v0.3.1"
$MINGW_BIN     = "C:\msys64\mingw64\bin"
$MINGW_INC     = "C:\msys64\mingw64\include"
$MINGW_LIB     = "C:\msys64\mingw64\lib"
$SCRIPT_DIR    = Split-Path -Parent $MyInvocation.MyCommand.Path

function Write-Step([string]$msg) { Write-Host "`n>>> $msg" -ForegroundColor Cyan }
function Write-OK([string]$msg)   { Write-Host "    OK: $msg" -ForegroundColor Green }
function Write-Info([string]$msg) { Write-Host "    $msg" -ForegroundColor Gray }

function Invoke-Proc {
    param([string]$Exe, [string[]]$Argv, [string]$Dir = $PWD.Path, [hashtable]$Env = @{})
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $Dir
    $quoted = foreach ($a in $Argv) { if ($a -match '\s') { '"' + $a + '"' } else { $a } }
    $psi.Arguments = $quoted -join " "
    $currentEnv = [System.Environment]::GetEnvironmentVariables("Process")
    foreach ($key in $currentEnv.Keys) {
        if (-not $psi.EnvironmentVariables.ContainsKey($key)) {
            try { $psi.EnvironmentVariables[$key] = $currentEnv[$key] } catch {}
        }
    }
    foreach ($key in $Env.Keys) { $psi.EnvironmentVariables[$key] = $Env[$key] }
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    return @{ ExitCode = $proc.ExitCode; Stdout = $stdout; Stderr = $stderr }
}

$gitExe = (Get-Command git -ErrorAction Stop).Source
$goExe  = (Get-Command go  -ErrorAction Stop).Source

Write-Step "Stap 1 / 4 - Broncode ophalen"

$srcDir = Join-Path $SCRIPT_DIR "src"
New-Item -ItemType Directory -Force -Path $srcDir | Out-Null

$midi2tciDir = Join-Path $srcDir "midi2tci"
$tciDir      = Join-Path $srcDir "tci-patched"

if (Test-Path (Join-Path $midi2tciDir ".git")) {
    Write-Info "midi2tci al aanwezig, git pull..."
    $r = Invoke-Proc $gitExe @("pull", "--ff-only") $midi2tciDir
    Write-Info $r.Stdout.Trim()
} else {
    Write-Info "git clone midi2tci..."
    $r = Invoke-Proc $gitExe @("clone", $MIDI2TCI_REPO, $midi2tciDir)
    if ($r.ExitCode -ne 0) { Write-Host $r.Stderr -ForegroundColor Red; throw "clone mislukt" }
    Write-OK "midi2tci gekloned"
}

if (Test-Path (Join-Path $tciDir ".git")) {
    Write-Skip "tci-patched al aanwezig"
} else {
    Write-Info "git clone tci $TCI_TAG..."
    $r = Invoke-Proc $gitExe @("clone", "--depth", "1", "--branch", $TCI_TAG, $TCI_REPO, $tciDir)
    if ($r.ExitCode -ne 0) { Write-Host $r.Stderr -ForegroundColor Red; throw "clone tci mislukt" }
    Write-OK "tci gekloned"
}

Write-Step "Stap 2 / 4 - Patches toepassen"

$patchDir = Join-Path $SCRIPT_DIR "patches"

$tciPatch    = Join-Path $patchDir "tci-notify-fix.patch"
$midi2tciPatch = Join-Path $patchDir "midi2tci.patch"

foreach ($pair in @(
    @{ Patch = $tciPatch;     Dir = $tciDir;      Name = "tci-notify-fix" },
    @{ Patch = $midi2tciPatch; Dir = $midi2tciDir; Name = "midi2tci"       }
)) {
    if (-not (Test-Path $pair.Patch)) { Write-Host "    Patch niet gevonden: $($pair.Patch)" -ForegroundColor Yellow; continue }
    $check = Invoke-Proc $gitExe @("apply", "--check", $pair.Patch) $pair.Dir
    if ($check.ExitCode -eq 0) {
        $apply = Invoke-Proc $gitExe @("apply", $pair.Patch) $pair.Dir
        if ($apply.ExitCode -eq 0) { Write-OK "Patch toegepast: $($pair.Name)" }
        else { Write-Host "    Patch FOUT: $($apply.Stderr)" -ForegroundColor Red }
    } else {
        $rev = Invoke-Proc $gitExe @("apply", "--check", "--reverse", $pair.Patch) $pair.Dir
        if ($rev.ExitCode -eq 0) { Write-Host "    Al toegepast: $($pair.Name)" -ForegroundColor Yellow }
        else { Write-Host "    Conflict: $($pair.Name) - handmatig controleren" -ForegroundColor Yellow }
    }
}

Write-Step "Stap 3 / 4 - go.mod replace instellen"

$goModPath = Join-Path $midi2tciDir "go.mod"
$goModContent = Get-Content $goModPath -Raw
$relTciPath = "..\src\tci-patched"

if ($goModContent -notlike "*replace github.com/ftl/tci*") {
    $r = Invoke-Proc $goExe @("mod", "edit", "-replace", "github.com/ftl/tci=$tciDir") $midi2tciDir
    if ($r.ExitCode -ne 0) { throw "go mod edit mislukt: $($r.Stderr)" }
    Write-OK "replace directive ingesteld"
} else {
    $r = Invoke-Proc $goExe @("mod", "edit", "-replace", "github.com/ftl/tci=$tciDir") $midi2tciDir
    Write-OK "replace directive bijgewerkt"
}

Write-Step "Stap 4 / 4 - Bouwen"

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$outputExe = Join-Path (Resolve-Path $OutputDir) "midi2tci.exe"

$env:PATH = "$MINGW_BIN;" + $env:PATH
$buildEnv = @{
    CGO_ENABLED = "1"
    CC          = Join-Path $MINGW_BIN "gcc.exe"
    CXX         = Join-Path $MINGW_BIN "g++.exe"
    CGO_CFLAGS  = "-I$MINGW_INC"
    CGO_LDFLAGS = "-L$MINGW_LIB -static-libgcc -static-libstdc++"
    PATH        = "$MINGW_BIN;" + $env:PATH
}

Write-Info "go build..."
$r = Invoke-Proc $goExe @("build", "-v", "-o", $outputExe, ".") $midi2tciDir $buildEnv

if ($r.ExitCode -ne 0) {
    Write-Info "Statisch mislukt, probeer dynamisch..."
    $buildEnv2 = $buildEnv.Clone()
    $buildEnv2["CGO_LDFLAGS"] = "-L$MINGW_LIB"
    $r2 = Invoke-Proc $goExe @("build", "-v", "-o", $outputExe, ".") $midi2tciDir $buildEnv2
    if ($r2.ExitCode -ne 0) {
        Write-Host ($r2.Stdout + $r2.Stderr) -split "`n" | Where-Object { $_ -match "error:" } | Select-Object -Last 20
        throw "go build mislukt"
    }
    Write-OK "Gecompileerd (dynamisch): $outputExe"
    foreach ($dll in @("librtmidi.dll","libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll")) {
        $src = Join-Path $MINGW_BIN $dll
        if (Test-Path $src) { Copy-Item $src (Split-Path $outputExe) -Force; Write-Info "DLL: $dll" }
    }
} else {
    Write-OK "Gecompileerd (statisch): $outputExe"
}

$configDest = Join-Path (Split-Path $outputExe) "config.json"
if (-not (Test-Path $configDest)) {
    Copy-Item (Join-Path $SCRIPT_DIR "config.example.json") $configDest
    Write-Info "config.example.json gekopieerd als config.json"
}

Write-Host ""
Write-Host "=== Klaar! ===" -ForegroundColor Green
Write-Host "  Uitvoerbaar: $outputExe"
Write-Host "  Starten:     midi2tci --config config.json"
