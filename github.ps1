#Requires -Version 5.1
<#
.SYNOPSIS
    Bouwt midi2tci en uploadt de huidige werkmap naar de 'develop' branch.

.DESCRIPTION
    Workflow:
      1. Voert build.ps1 uit (toolchain check + compileren)
      2. Bij succes: commit alle lokale wijzigingen naar de 'develop' branch
      3. Pusht 'develop' naar origin (maakt de branch op afstand aan als nodig)

    Geen tag, geen merge naar main. Voor een release naar main gebruik release.ps1.

.PARAMETER Message
    Commit message. Standaard: "wip: build $(VERSION)".

.PARAMETER Force
    Forceer push (gebruik voorzichtig).
#>
param(
    [string]$Message = "",
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $SCRIPT_DIR "common.ps1")

$VERSION = Get-VersionFromFile $SCRIPT_DIR
if (-not $Message) { $Message = "wip: build $VERSION" }

Write-Host ""
Write-Host "=== midi2tci github upload $VERSION ===" -ForegroundColor White

# Stap 1 - Build
Write-Step "Stap 1 / 4 - Bouwen via build.ps1"
$buildScript = Join-Path $SCRIPT_DIR "build.ps1"
if (-not (Test-Path $buildScript)) { throw "build.ps1 niet gevonden" }
& $buildScript
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { throw "build.ps1 mislukt met code $LASTEXITCODE" }

# Stap 2 - Git check
Write-Step "Stap 2 / 4 - Git status"
$gitExe = Require-Tool "git"

# Controleer of we in een git repo zitten
$r = Invoke-Proc $gitExe @("rev-parse", "--is-inside-work-tree") $SCRIPT_DIR
if ($r.ExitCode -ne 0) { throw "Dit is geen git repository. Initialiseer met 'git init' en voeg een remote toe." }

# Controleer of er een remote 'origin' is
$r = Invoke-Proc $gitExe @("remote", "get-url", "origin") $SCRIPT_DIR
if ($r.ExitCode -ne 0) {
    Write-Err "Geen remote 'origin' geconfigureerd."
    Write-Info "Voeg toe met: git remote add origin https://github.com/USER/REPO.git"
    throw "geen remote"
}
$originUrl = $r.Stdout.Trim()
Write-OK "remote: $originUrl"

$currentBranch = Resolve-GitBranch $gitExe $SCRIPT_DIR
Write-Info "huidige branch: $currentBranch"

# Stap 3 - Switch naar develop en commit
Write-Step "Stap 3 / 4 - Wijzigingen naar 'develop'"

# Bestaat develop al lokaal?
$r = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/heads/develop") $SCRIPT_DIR
$developExists = ($r.ExitCode -eq 0)

if ($developExists) {
    Write-Info "Lokale 'develop' bestaat - switchen"
    $r = Invoke-Proc $gitExe @("checkout", "develop") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) {
        Write-Err $r.Stderr
        throw "kan niet naar develop switchen - mogelijk niet-gecommite wijzigingen. Commit of stash ze eerst."
    }
    Write-OK "naar 'develop' geswitched"
} else {
    Write-Info "Lokale 'develop' bestaat niet - aanmaken vanaf $currentBranch"
    $r = Invoke-Proc $gitExe @("checkout", "-b", "develop") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "kan develop niet aanmaken" }
    Write-OK "'develop' aangemaakt"
}

# Voeg alle wijzigingen toe (behalve src/ en bin/ - die staan in .gitignore)
$r = Invoke-Proc $gitExe @("add", "-A") $SCRIPT_DIR
if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "git add mislukt" }

# Check of er iets te committen valt
$r = Invoke-Proc $gitExe @("diff", "--cached", "--quiet") $SCRIPT_DIR
if ($r.ExitCode -eq 0) {
    Write-Skip "geen wijzigingen om te committen"
} else {
    $r = Invoke-Proc $gitExe @("commit", "-m", $Message) $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "commit mislukt" }
    Write-OK "commit: $Message"
}

# Stap 4 - Push naar origin
Write-Step "Stap 4 / 4 - Push naar origin/develop"
$pushArgs = @("push", "-u", "origin", "develop")
if ($Force) { $pushArgs = @("push", "--force-with-lease", "-u", "origin", "develop") }

$r = Invoke-Proc $gitExe $pushArgs $SCRIPT_DIR
if ($r.ExitCode -ne 0) {
    Write-Err $r.Stderr
    Write-Info "Eventueel handmatig: git push -u origin develop"
    throw "push mislukt"
}
Write-OK "gepusht naar origin/develop"
if ($r.Stderr) { Write-Info ($r.Stderr -split "`n" | Select-Object -Last 5 | Out-String).Trim() }

Write-Host ""
Write-Host "=== Upload geslaagd! ===" -ForegroundColor Green
Write-Host "  Branch  : develop"
Write-Host "  Versie  : $VERSION"
Write-Host "  Bekijk  : ${originUrl}/tree/develop"
Write-Host ""
Write-Host "  Voor een release naar 'main' gebruik: .\release.ps1" -ForegroundColor White
Write-Host ""
