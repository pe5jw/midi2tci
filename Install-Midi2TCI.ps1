#Requires -Version 5.1
<#
.SYNOPSIS
    Installeert midi2tci en alle vereiste software op Windows 11.
.PARAMETER InstallDir
    Installatiemap. Standaard: C:\midi2tci
.PARAMETER ConfigFile
    Pad naar bestaand config.json (optioneel).
#>

[CmdletBinding()]
param(
    [string]$InstallDir = "C:\midi2tci",
    [string]$ConfigFile = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$GO_VERSION = "1.22.5"
$GO_MSI     = "go$GO_VERSION.windows-amd64.msi"
$GO_URL     = "https://golang.org/dl/$GO_MSI"
$GIT_URL    = "https://github.com/git-for-windows/git/releases/download/v2.45.2.windows.1/Git-2.45.2-64-bit.exe"
$MSYS2_URL  = "https://github.com/msys2/msys2-installer/releases/download/2024-01-13/msys2-x86_64-20240113.exe"
$MSYS2_DIR  = "C:\msys64"
$REPO_URL   = "https://github.com/ftl/midi2tci.git"
$SOURCE_DIR = Join-Path $InstallDir "src"
$BIN_DIR    = Join-Path $InstallDir "bin"
$MINGW_BIN  = Join-Path $MSYS2_DIR "mingw64\bin"
$MINGW_INC  = Join-Path $MSYS2_DIR "mingw64\include"
$MINGW_LIB  = Join-Path $MSYS2_DIR "mingw64\lib"

function Write-Step([string]$msg) {
    Write-Host ""
    Write-Host ">>> $msg" -ForegroundColor Cyan
}
function Write-OK([string]$msg)   { Write-Host "    OK: $msg" -ForegroundColor Green }
function Write-Skip([string]$msg) { Write-Host "    Overgeslagen: $msg" -ForegroundColor Yellow }
function Write-Info([string]$msg) { Write-Host "    $msg" -ForegroundColor Gray }
function Write-Warn([string]$msg) { Write-Host "    WAARSCHUWING: $msg" -ForegroundColor Yellow }

function Test-Admin {
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object System.Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-FileIfMissing([string]$url, [string]$dest) {
    if (-not (Test-Path $dest)) {
        Write-Info "Downloaden: $url"
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile($url, $dest)
    } else {
        Write-Info "Al aanwezig: $dest"
    }
}

function Refresh-Path {
    $env:PATH = [System.Environment]::GetEnvironmentVariable("PATH","Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("PATH","User")
}

function Add-ToSystemPath([string]$dir) {
    $current = [System.Environment]::GetEnvironmentVariable("PATH","Machine")
    if ($current -notlike "*$dir*") {
        [System.Environment]::SetEnvironmentVariable("PATH","$current;$dir","Machine")
        $env:PATH = "$env:PATH;$dir"
        Write-OK "Toegevoegd aan PATH: $dir"
    } else {
        Write-Skip "$dir staat al in PATH"
    }
}

# Roept een extern programma aan zonder dat PowerShell stderr als fout behandelt.
# $Exe  : volledig pad of naam van het programma
# $Argv : array van losse argumenten (elk element = 1 argument, geen extra quoting nodig)
# $Dir  : werkmap
# $Env  : hashtable met extra/overschreven omgevingsvariabelen
# Retourneert hashtable: ExitCode, Stdout, Stderr
function Invoke-Proc {
    param(
        [string]   $Exe,
        [string[]] $Argv,
        [string]   $Dir = $PWD.Path,
        [hashtable]$Env = @{}
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $Exe
    $psi.UseShellExecute        = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow         = $true
    $psi.WorkingDirectory       = $Dir

    # Bouw Arguments string op met correcte quoting voor spaties
    $quoted = foreach ($a in $Argv) {
        if ($a -match '\s') { '"' + $a + '"' } else { $a }
    }
    $psi.Arguments = $quoted -join " "

    # Kopieer huidige procesomgeving
    $currentEnv = [System.Environment]::GetEnvironmentVariables("Process")
    foreach ($key in $currentEnv.Keys) {
        if (-not $psi.EnvironmentVariables.ContainsKey($key)) {
            try { $psi.EnvironmentVariables[$key] = $currentEnv[$key] } catch {}
        }
    }
    # Overschrijf met meegegeven waarden
    foreach ($key in $Env.Keys) {
        $psi.EnvironmentVariables[$key] = $Env[$key]
    }

    $proc   = [System.Diagnostics.Process]::Start($psi)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()

    return @{
        ExitCode = $proc.ExitCode
        Stdout   = $stdout
        Stderr   = $stderr
        Output   = ($stdout + $stderr).Trim()
    }
}

function Show-Output([hashtable]$r, [int]$lines = 30) {
    ($r.Stdout + $r.Stderr) -split "`n" |
        Where-Object { $_.Trim() } |
        Select-Object -Last $lines |
        ForEach-Object { Write-Host "      $_" -ForegroundColor Red }
}

function Invoke-Pacman([string[]]$packages) {
    $bash = Join-Path $MSYS2_DIR "usr\bin\bash.exe"
    $cmd  = "pacman -S --noconfirm " + ($packages -join " ")
    Write-Info $cmd
    $r = Invoke-Proc $bash @("-lc", $cmd)
    if ($r.ExitCode -ne 0) {
        Show-Output $r
        throw "pacman mislukt voor: $($packages -join ' ')"
    }
}

# ============================================================
# 0. Admin-check
# ============================================================
Write-Host ""
Write-Host "=== midi2tci Installer voor Windows 11 ===" -ForegroundColor White

if (-not (Test-Admin)) {
    Write-Host "FOUT: Als Administrator uitvoeren." -ForegroundColor Red
    exit 1
}

$tmp = Join-Path $env:TEMP "midi2tci-install"
New-Item -ItemType Directory -Force -Path $tmp        | Out-Null
New-Item -ItemType Directory -Force -Path $BIN_DIR    | Out-Null
New-Item -ItemType Directory -Force -Path $SOURCE_DIR | Out-Null

# ============================================================
# 1. Git
# ============================================================
Write-Step "Stap 1 / 6 - Git"
if (Get-Command git -ErrorAction SilentlyContinue) {
    Write-Skip "Git al aanwezig"
} else {
    $inst = Join-Path $tmp "git-installer.exe"
    Get-FileIfMissing $GIT_URL $inst
    Write-Info "Installeren..."
    Start-Process -FilePath $inst -ArgumentList "/VERYSILENT","/NORESTART","/COMPONENTS=gitlfs" -Wait
    Refresh-Path
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "Git installatie mislukt." }
    Write-OK "Git geinstalleerd"
}

# ============================================================
# 2. Go
# ============================================================
Write-Step "Stap 2 / 6 - Go $GO_VERSION"
$goNeedsInstall = $true
if (Get-Command go -ErrorAction SilentlyContinue) {
    $r = Invoke-Proc "go.exe" @("version")
    if ($r.Stdout -match "go(\d+\.\d+)") {
        if ([version]$Matches[1] -ge [version]"1.19") {
            Write-Skip "Go $($Matches[1]) al aanwezig"
            $goNeedsInstall = $false
        }
    }
}
if ($goNeedsInstall) {
    $inst = Join-Path $tmp $GO_MSI
    Get-FileIfMissing $GO_URL $inst
    Write-Info "Installeren..."
    Start-Process -FilePath "msiexec.exe" -ArgumentList "/i","`"$inst`"","/quiet","/norestart" -Wait
    Refresh-Path
    if (-not (Get-Command go -ErrorAction SilentlyContinue)) { throw "Go installatie mislukt." }
    Write-OK "Go geinstalleerd"
}

# ============================================================
# 3. MSYS2
# ============================================================
Write-Step "Stap 3 / 6 - MSYS2"
$msys2Bash = Join-Path $MSYS2_DIR "usr\bin\bash.exe"
if (Test-Path $msys2Bash) {
    Write-Skip "MSYS2 al aanwezig in $MSYS2_DIR"
} else {
    $inst = Join-Path $tmp "msys2-installer.exe"
    Get-FileIfMissing $MSYS2_URL $inst
    Write-Info "Installeren naar $MSYS2_DIR (kan enkele minuten duren)..."
    Start-Process -FilePath $inst -ArgumentList "--root",$MSYS2_DIR,"--confirm-command","install" -Wait
    if (-not (Test-Path $msys2Bash)) { throw "MSYS2 installatie mislukt." }
    Write-OK "MSYS2 geinstalleerd"
    Write-Info "pacman database updaten..."
    Invoke-Proc $msys2Bash @("-lc", "pacman -Syuu --noconfirm") | Out-Null
}

# ============================================================
# 4. GCC toolchain + rtmidi
# ============================================================
Write-Step "Stap 4 / 6 - GCC toolchain + rtmidi"
$gccExe    = Join-Path $MINGW_BIN "gcc.exe"
$rtmidiLib = Join-Path $MINGW_LIB "librtmidi.a"

if (-not (Test-Path $gccExe)) {
    Write-Info "Installeren: mingw-w64-x86_64-toolchain..."
    Invoke-Pacman @("mingw-w64-x86_64-toolchain")
    Write-OK "GCC toolchain geinstalleerd"
} else {
    Write-Skip "GCC al aanwezig"
}
if (-not (Test-Path $rtmidiLib)) {
    Write-Info "Installeren: rtmidi..."
    Invoke-Pacman @("mingw-w64-x86_64-rtmidi")
    Write-OK "rtmidi geinstalleerd"
} else {
    Write-Skip "rtmidi al aanwezig"
}

$env:PATH = "$MINGW_BIN;" + $env:PATH
Add-ToSystemPath $MINGW_BIN

# ============================================================
# 5. Broncode klonen en compileren
# ============================================================
Write-Step "Stap 5 / 6 - midi2tci klonen en compileren"

$repoDir = Join-Path $SOURCE_DIR "midi2tci"

# Zoek git.exe expliciet op zodat we het volledige pad hebben
$gitExe = (Get-Command git -ErrorAction Stop).Source

if (Test-Path (Join-Path $repoDir ".git")) {
    Write-Info "Repository al aanwezig, git pull..."
    $r = Invoke-Proc $gitExe @("pull", "--ff-only") $repoDir
    Write-Info $r.Stdout.Trim()
    if ($r.ExitCode -ne 0) {
        Write-Warn "git pull mislukt (waarschijnlijk lokale wijzigingen), doorgaan..."
    }
} else {
    Write-Info "git clone $REPO_URL"
    $r = Invoke-Proc $gitExe @("clone", $REPO_URL, $repoDir)
    if ($r.ExitCode -ne 0) { Show-Output $r; throw "git clone mislukt" }
    Write-OK "Repository gekloned"
}

# Patch-bestanden toepassen
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$patches   = Get-ChildItem -Path $scriptDir -Filter "*.patch" -ErrorAction SilentlyContinue
foreach ($patch in $patches) {
    Write-Info "Controleren patch: $($patch.Name)"

    # Dry-run: kan de patch worden toegepast?
    $check = Invoke-Proc $gitExe @("apply", "--check", $patch.FullName) $repoDir
    if ($check.ExitCode -eq 0) {
        $apply = Invoke-Proc $gitExe @("apply", $patch.FullName) $repoDir
        if ($apply.ExitCode -eq 0) {
            Write-OK "Patch toegepast: $($patch.Name)"
        } else {
            Write-Warn "Patch toepassen mislukt: $($patch.Name)"
            Show-Output $apply 10
        }
    } else {
        # Controleer of patch al is toegepast
        $rev = Invoke-Proc $gitExe @("apply", "--check", "--reverse", $patch.FullName) $repoDir
        if ($rev.ExitCode -eq 0) {
            Write-Skip "Patch al eerder toegepast: $($patch.Name)"
        } else {
            Write-Warn "Patch overgeslagen (conflict): $($patch.Name)"
        }
    }
}

# CGo omgeving
$goExe   = (Get-Command go -ErrorAction Stop).Source
$buildEnv = @{
    CGO_ENABLED = "1"
    CC          = Join-Path $MINGW_BIN "gcc.exe"
    CXX         = Join-Path $MINGW_BIN "g++.exe"
    CGO_CFLAGS  = "-I$MINGW_INC"
    CGO_LDFLAGS = "-L$MINGW_LIB -static-libgcc -static-libstdc++"
    PATH        = "$MINGW_BIN;" + $env:PATH
}

$outputExe = Join-Path $BIN_DIR "midi2tci.exe"

Write-Host ""
Write-Info "--- Build-omgeving ---"
Write-Info "go.exe      = $goExe"
Write-Info "CC          = $($buildEnv.CC)"
Write-Info "GCC aanwezig= $(Test-Path $buildEnv.CC)"
Write-Info "rtmidi lib  = $(Test-Path $rtmidiLib)"
Write-Info "CGO_CFLAGS  = $($buildEnv.CGO_CFLAGS)"
Write-Info "CGO_LDFLAGS = $($buildEnv.CGO_LDFLAGS)"
Write-Host ""

# Statische build
Write-Info "go build statisch..."
$r = Invoke-Proc $goExe @("build", "-v", "-o", $outputExe, ".") $repoDir $buildEnv

if ($r.ExitCode -ne 0) {
    Write-Warn "Statische build mislukt, probeer dynamisch..."
    $r.Stderr -split "`n" | Where-Object { $_ -match "error:|undefined|cannot" } |
        Select-Object -Last 15 | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }

    # Fallback: dynamisch linken
    $buildEnv2 = $buildEnv.Clone()
    $buildEnv2["CGO_LDFLAGS"] = "-L$MINGW_LIB"
    $r2 = Invoke-Proc $goExe @("build", "-v", "-o", $outputExe, ".") $repoDir $buildEnv2

    if ($r2.ExitCode -ne 0) {
        Write-Host ""
        Write-Host "    Build mislukt. Relevante fouten:" -ForegroundColor Red
        ($r2.Stdout + $r2.Stderr) -split "`n" |
            Where-Object { $_ -match "error:|undefined|cannot|FAIL" } |
            Select-Object -Last 20 |
            ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
        throw "go build mislukt."
    }

    Write-OK "Gecompileerd (dynamisch): $outputExe"
    Write-Info "DLLs kopieren naar $BIN_DIR..."
    foreach ($dll in @("librtmidi.dll","libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll")) {
        $src = Join-Path $MINGW_BIN $dll
        if (Test-Path $src) { Copy-Item $src $BIN_DIR -Force; Write-OK "DLL: $dll" }
        else { Write-Warn "DLL niet gevonden: $dll" }
    }
} else {
    Write-OK "Gecompileerd (statisch): $outputExe"
}

# Configuratiebestand
$destConfig = Join-Path $InstallDir "config.json"
if ($ConfigFile -and (Test-Path $ConfigFile)) {
    Copy-Item $ConfigFile $destConfig -Force
    Write-OK "Config gekopieerd: $destConfig"
} elseif (-not (Test-Path $destConfig)) {
    Copy-Item (Join-Path $repoDir "example_config.json") $destConfig
    Write-OK "Voorbeeldconfig: $destConfig"
    Write-Host "    Pas $destConfig aan naar jouw MIDI-controller." -ForegroundColor Yellow
}

Add-ToSystemPath $BIN_DIR

# ============================================================
# 6. Startmenu-snelkoppeling
# ============================================================
Write-Step "Stap 6 / 6 - Startmenu-snelkoppeling"
$startMenu = [System.Environment]::GetFolderPath("CommonPrograms")
$lnkPath   = Join-Path $startMenu "midi2tci.lnk"
$wsh = New-Object -ComObject WScript.Shell
$lnk = $wsh.CreateShortcut($lnkPath)
$lnk.TargetPath       = "cmd.exe"
$lnk.Arguments        = "/k `"$outputExe`" --config `"$destConfig`""
$lnk.WorkingDirectory = $InstallDir
$lnk.Description      = "midi2tci - MIDI controller voor ExpertSDR via TCI"
$lnk.Save()
Write-OK "Snelkoppeling: $lnkPath"

# ============================================================
# Gereed
# ============================================================
Write-Host ""
Write-Host "=== Installatie geslaagd! ===" -ForegroundColor Green
Write-Host "  Uitvoerbaar : $outputExe" -ForegroundColor Green
Write-Host "  Configuratie: $destConfig" -ForegroundColor Green
Write-Host "  Broncode    : $repoDir" -ForegroundColor Green
Write-Host ""
Write-Host "  Snel starten (open een NIEUW terminalvenster):" -ForegroundColor White
Write-Host "    midi2tci list"
Write-Host "    midi2tci learn --config config.json"
Write-Host "    midi2tci --config config.json"
Write-Host ""
