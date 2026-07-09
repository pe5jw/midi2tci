#Requires -Version 5.1
<#
.SYNOPSIS
    Installeert afhankelijkheden voor midi2tci op Windows 11 (Git, Go, MSYS2, rtmidi).

.DESCRIPTION
    Eenmalig draaien als Administrator. Daarna gebruik build.ps1 om te compileren
    en github.ps1 om naar de develop branch te uploaden.

    Stappen:
      1. Git
      2. Go 1.22
      3. MSYS2 (in C:\msys64)
      4. mingw-w64 GCC + rtmidi via pacman

    Doet GEEN build, GEEN clone van midi2tci broncode. Dat hoort bij build.ps1.

.EXAMPLE
    PowerShell -ExecutionPolicy Bypass -File .\setup.ps1
#>
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $SCRIPT_DIR "common.ps1")

$GO_VERSION = "1.22.5"
$GO_MSI     = "go$GO_VERSION.windows-amd64.msi"
$GO_URL     = "https://golang.org/dl/$GO_MSI"
$GIT_URL    = "https://github.com/git-for-windows/git/releases/download/v2.45.2.windows.1/Git-2.45.2-64-bit.exe"
$MSYS2_URL  = "https://github.com/msys2/msys2-installer/releases/download/2024-01-13/msys2-x86_64-20240113.exe"
$MSYS2_DIR  = "C:\msys64"
$MINGW_BIN  = Join-Path $MSYS2_DIR "mingw64\bin"
$MINGW_LIB  = Join-Path $MSYS2_DIR "mingw64\lib"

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
        Write-Info "Al gedownload: $dest"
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
        Write-OK "toegevoegd aan PATH: $dir"
    } else {
        Write-Skip "$dir staat al in PATH"
    }
}

function Invoke-Pacman([string[]]$packages) {
    $bash = Join-Path $MSYS2_DIR "usr\bin\bash.exe"
    $cmd  = "pacman -S --noconfirm " + ($packages -join " ")
    Write-Info $cmd
    $r = Invoke-Proc $bash @("-lc", $cmd)
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "pacman mislukt voor: $($packages -join ' ')" }
}

Write-Host ""
Write-Host "=== midi2tci setup - afhankelijkheden ===" -ForegroundColor White

if (-not (Test-Admin)) {
    Write-Err "Voer dit script uit als Administrator."
    exit 1
}

$tmp = Join-Path $env:TEMP "midi2tci-setup"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

# Stap 1 - Git
Write-Step "Stap 1 / 4 - Git"
if (Get-Command git -ErrorAction SilentlyContinue) {
    Write-Skip "Git al aanwezig"
} else {
    $inst = Join-Path $tmp "git-installer.exe"
    Get-FileIfMissing $GIT_URL $inst
    Write-Info "stille installatie..."
    Start-Process -FilePath $inst -ArgumentList "/VERYSILENT","/NORESTART","/COMPONENTS=gitlfs" -Wait
    Refresh-Path
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "Git installatie mislukt" }
    Write-OK "Git geinstalleerd"
}

# Stap 2 - Go
Write-Step "Stap 2 / 4 - Go $GO_VERSION"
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
    Write-Info "stille installatie..."
    Start-Process -FilePath "msiexec.exe" -ArgumentList "/i","`"$inst`"","/quiet","/norestart" -Wait
    Refresh-Path
    if (-not (Get-Command go -ErrorAction SilentlyContinue)) { throw "Go installatie mislukt" }
    Write-OK "Go geinstalleerd"
}

# Stap 3 - MSYS2
Write-Step "Stap 3 / 4 - MSYS2"
$msys2Bash = Join-Path $MSYS2_DIR "usr\bin\bash.exe"
if (Test-Path $msys2Bash) {
    Write-Skip "MSYS2 al aanwezig in $MSYS2_DIR"
} else {
    $inst = Join-Path $tmp "msys2-installer.exe"
    Get-FileIfMissing $MSYS2_URL $inst
    Write-Info "installeren naar $MSYS2_DIR (kan enkele minuten duren)..."
    Start-Process -FilePath $inst -ArgumentList "--root",$MSYS2_DIR,"--confirm-command","install" -Wait
    if (-not (Test-Path $msys2Bash)) { throw "MSYS2 installatie mislukt" }
    Write-OK "MSYS2 geinstalleerd"
    Write-Info "pacman database updaten..."
    Invoke-Proc $msys2Bash @("-lc", "pacman -Syuu --noconfirm") | Out-Null
}

# Stap 4 - GCC toolchain + rtmidi
Write-Step "Stap 4 / 4 - GCC toolchain + rtmidi"
$gccExe    = Join-Path $MINGW_BIN "gcc.exe"
$rtmidiLib = Join-Path $MINGW_LIB "librtmidi.a"

if (-not (Test-Path $gccExe)) {
    Write-Info "installeren: mingw-w64-x86_64-toolchain..."
    Invoke-Pacman @("mingw-w64-x86_64-toolchain")
    Write-OK "GCC toolchain geinstalleerd"
} else {
    Write-Skip "GCC al aanwezig"
}

if (-not (Test-Path $rtmidiLib)) {
    Write-Info "installeren: rtmidi..."
    Invoke-Pacman @("mingw-w64-x86_64-rtmidi")
    Write-OK "rtmidi geinstalleerd"
} else {
    Write-Skip "rtmidi al aanwezig"
}

Add-ToSystemPath $MINGW_BIN

Write-Host ""
Write-Host "=== Setup geslaagd! ===" -ForegroundColor Green
Write-Host ""
Write-Host "Volgende stappen:" -ForegroundColor White
Write-Host "  Compileren           : .\build.ps1"
Write-Host "  Uploaden naar GitHub : .\github.ps1"
Write-Host "  Release naar main    : .\release.ps1 -Version v0.1.2"
Write-Host ""
