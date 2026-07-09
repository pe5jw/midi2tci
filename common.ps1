# common.ps1 - gedeelde functies voor build/github/release scripts
# Niet rechtstreeks uitvoeren - via 'dot source':  . .\common.ps1

function Write-Step([string]$msg) { Write-Host "`n>>> $msg" -ForegroundColor Cyan }
function Write-OK([string]$msg)   { Write-Host "    OK: $msg" -ForegroundColor Green }
function Write-Info([string]$msg) { Write-Host "    $msg" -ForegroundColor Gray }
function Write-Skip([string]$msg) { Write-Host "    Overgeslagen: $msg" -ForegroundColor Yellow }
function Write-Warn([string]$msg) { Write-Host "    WAARSCHUWING: $msg" -ForegroundColor Yellow }
function Write-Err([string]$msg)  { Write-Host "    FOUT: $msg" -ForegroundColor Red }

# Invoke-Proc - draait een extern programma zonder NativeCommandError.
# $Argv MOET een string array zijn (@("arg1","arg2")), niet een string met spaties.
function Invoke-Proc {
    param(
        [string]$Exe,
        [string[]]$Argv,
        [string]$Dir = $PWD.Path,
        [hashtable]$Env = @{}
    )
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

function Get-VersionFromFile([string]$scriptDir) {
    $verFile = Join-Path $scriptDir "VERSION"
    if (Test-Path $verFile) {
        return (Get-Content $verFile -Raw).Trim()
    }
    return "v0.0.0-dev"
}

function Require-Tool([string]$name) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if (-not $cmd) { throw "$name niet gevonden in PATH. Installeer eerst." }
    return $cmd.Source
}

function Resolve-GitBranch([string]$gitExe, [string]$repoDir) {
    $r = Invoke-Proc $gitExe @("rev-parse", "--abbrev-ref", "HEAD") $repoDir
    if ($r.ExitCode -ne 0) { return $null }
    return $r.Stdout.Trim()
}
