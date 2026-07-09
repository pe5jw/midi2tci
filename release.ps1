#Requires -Version 5.1
<#
.SYNOPSIS
    Brengt 'develop' uit als nieuwe release op 'main'.

.DESCRIPTION
    Workflow:
      1. Lees huidige versie uit VERSION bestand (=de oude main versie)
      2. Maak backup van huidige main als 'release/<oude-versie>' branch
      3. Bump versie in VERSION bestand naar de nieuwe (parameter -Version)
      4. Commit de versie-bump op develop
      5. Merge develop in main (fast-forward of merge commit)
      6. Tag main als de nieuwe versie
      7. Push alles naar origin

.PARAMETER Version
    Nieuwe versie (verplicht). Voorbeeld: v0.1.2

.PARAMETER DryRun
    Toon wat er zou gebeuren zonder iets te wijzigen.

.EXAMPLE
    .\release.ps1 -Version v0.1.2
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$Version,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $SCRIPT_DIR "common.ps1")

# Valideer versie-formaat
if ($Version -notmatch '^v\d+\.\d+\.\d+(-[a-zA-Z0-9.]+)?$') {
    throw "Versie moet vorm 'vX.Y.Z' hebben, bijvoorbeeld v0.1.2"
}

$OldVersion = Get-VersionFromFile $SCRIPT_DIR

Write-Host ""
Write-Host "=== midi2tci release ===" -ForegroundColor White
Write-Host "  Oude versie (main) : $OldVersion"
Write-Host "  Nieuwe versie      : $Version"
if ($DryRun) { Write-Host "  Modus              : DRY RUN (geen wijzigingen)" -ForegroundColor Yellow }
Write-Host ""

if ($OldVersion -eq $Version) {
    throw "Nieuwe versie ($Version) is gelijk aan huidige ($OldVersion). Verhoog VERSION eerst of kies een andere."
}

$gitExe = Require-Tool "git"

# Stap 1 - Status check
Write-Step "Stap 1 / 7 - Git status controleren"

$r = Invoke-Proc $gitExe @("rev-parse", "--is-inside-work-tree") $SCRIPT_DIR
if ($r.ExitCode -ne 0) { throw "Dit is geen git repository" }

$r = Invoke-Proc $gitExe @("remote", "get-url", "origin") $SCRIPT_DIR
if ($r.ExitCode -ne 0) { throw "Geen remote 'origin' geconfigureerd" }
$originUrl = $r.Stdout.Trim()
Write-OK "remote: $originUrl"

# Check werkmap schoon
$r = Invoke-Proc $gitExe @("status", "--porcelain") $SCRIPT_DIR
if ($r.Stdout.Trim()) {
    Write-Err "Werkmap bevat niet-gecommite wijzigingen:"
    Write-Host $r.Stdout -ForegroundColor Yellow
    throw "Commit of stash eerst (gebruik github.ps1)"
}
Write-OK "werkmap schoon"

# Stap 2 - Fetch alles
Write-Step "Stap 2 / 7 - Fetch van origin"
$r = Invoke-Proc $gitExe @("fetch", "--all", "--tags") $SCRIPT_DIR
if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "fetch mislukt" }
Write-OK "fetched"

# Stap 3 - Branches controleren
Write-Step "Stap 3 / 7 - Branches controleren"

# Bestaat develop?
$r = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/heads/develop") $SCRIPT_DIR
if ($r.ExitCode -ne 0) {
    # Probeer origin/develop te volgen
    $r2 = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/remotes/origin/develop") $SCRIPT_DIR
    if ($r2.ExitCode -ne 0) { throw "Branch 'develop' bestaat niet (lokaal noch remote). Run eerst github.ps1." }
    $r = Invoke-Proc $gitExe @("checkout", "-b", "develop", "origin/develop") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "kan develop niet aanmaken vanaf origin" }
    Write-OK "lokale 'develop' aangemaakt vanaf origin/develop"
} else {
    Write-OK "develop branch bestaat"
}

# Bestaat main?
$r = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/heads/main") $SCRIPT_DIR
$hasMain = ($r.ExitCode -eq 0)
if (-not $hasMain) {
    $r2 = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/remotes/origin/main") $SCRIPT_DIR
    if ($r2.ExitCode -eq 0) {
        $r = Invoke-Proc $gitExe @("checkout", "-b", "main", "origin/main") $SCRIPT_DIR
        if ($r.ExitCode -ne 0) { throw "kan main niet aanmaken vanaf origin" }
        Write-OK "lokale 'main' aangemaakt vanaf origin/main"
        $hasMain = $true
    }
}

# Stap 4 - Backup huidige main
Write-Step "Stap 4 / 7 - Backup van huidige main"

if ($hasMain) {
    $backupBranch = "release/$OldVersion"
    $r = Invoke-Proc $gitExe @("show-ref", "--verify", "--quiet", "refs/heads/$backupBranch") $SCRIPT_DIR
    if ($r.ExitCode -eq 0) {
        Write-Skip "backup branch '$backupBranch' bestaat al"
    } else {
        if ($DryRun) {
            Write-Info "[DRY] zou branch aanmaken: $backupBranch <- main"
        } else {
            $r = Invoke-Proc $gitExe @("branch", $backupBranch, "main") $SCRIPT_DIR
            if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "backup branch aanmaken mislukt" }
            Write-OK "backup: $backupBranch"
        }
    }
} else {
    Write-Skip "geen main aanwezig - eerste release"
}

# Stap 5 - Bump VERSION en commit op develop
Write-Step "Stap 5 / 7 - Versie bumpen op develop"

if ($DryRun) {
    Write-Info "[DRY] zou VERSION wijzigen van $OldVersion naar $Version op develop"
} else {
    $r = Invoke-Proc $gitExe @("checkout", "develop") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "checkout develop mislukt" }

    $verFile = Join-Path $SCRIPT_DIR "VERSION"
    Set-Content -Path $verFile -Value $Version -NoNewline

    $r = Invoke-Proc $gitExe @("add", "VERSION") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "git add VERSION mislukt" }

    $r = Invoke-Proc $gitExe @("diff", "--cached", "--quiet") $SCRIPT_DIR
    if ($r.ExitCode -eq 0) {
        Write-Skip "VERSION ongewijzigd (was al $Version?)"
    } else {
        $r = Invoke-Proc $gitExe @("commit", "-m", "release: $Version") $SCRIPT_DIR
        if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "commit mislukt" }
        Write-OK "VERSION bumped naar $Version op develop"
    }
}

# Stap 6 - Merge develop in main
Write-Step "Stap 6 / 7 - Develop naar main brengen"

if ($DryRun) {
    Write-Info "[DRY] zou develop in main mergen en tag $Version aanmaken"
} else {
    if (-not $hasMain) {
        # Eerste release - maak main aan vanaf develop
        $r = Invoke-Proc $gitExe @("checkout", "-b", "main") $SCRIPT_DIR
        if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "main aanmaken mislukt" }
        Write-OK "main aangemaakt vanaf develop"
    } else {
        $r = Invoke-Proc $gitExe @("checkout", "main") $SCRIPT_DIR
        if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "checkout main mislukt" }
        # Hard merge develop in main (alle inhoud van develop wordt main)
        $r = Invoke-Proc $gitExe @("merge", "--no-ff", "develop", "-m", "release: merge develop into main for $Version") $SCRIPT_DIR
        if ($r.ExitCode -ne 0) {
            Write-Err $r.Stderr
            Write-Info "Bij merge-conflict: los handmatig op, commit, en draai release.ps1 opnieuw"
            throw "merge mislukt"
        }
        Write-OK "develop gemerged in main"
    }

    # Tag
    $r = Invoke-Proc $gitExe @("tag", "-a", $Version, "-m", "Release $Version") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Warn $r.Stderr } else { Write-OK "tag aangemaakt: $Version" }
}

# Stap 7 - Push alles
Write-Step "Stap 7 / 7 - Push naar origin"

if ($DryRun) {
    Write-Info "[DRY] zou pushen: develop, main, tag $Version, backup branches"
} else {
    # Push develop (met versie-bump)
    $r = Invoke-Proc $gitExe @("push", "-u", "origin", "develop") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "push develop mislukt" }
    Write-OK "develop gepusht"

    # Push main
    $r = Invoke-Proc $gitExe @("push", "-u", "origin", "main") $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Err $r.Stderr; throw "push main mislukt" }
    Write-OK "main gepusht"

    # Push backup branch
    if ($hasMain) {
        $backupBranch = "release/$OldVersion"
        $r = Invoke-Proc $gitExe @("push", "-u", "origin", $backupBranch) $SCRIPT_DIR
        if ($r.ExitCode -ne 0) { Write-Warn "push $backupBranch mislukt: $($r.Stderr)" }
        else { Write-OK "$backupBranch gepusht" }
    }

    # Push tag
    $r = Invoke-Proc $gitExe @("push", "origin", $Version) $SCRIPT_DIR
    if ($r.ExitCode -ne 0) { Write-Warn "push tag mislukt: $($r.Stderr)" }
    else { Write-OK "tag $Version gepusht" }
}

Write-Host ""
Write-Host "=== Release geslaagd! ===" -ForegroundColor Green
Write-Host "  Vorige versie : $OldVersion -> bewaard in branch 'release/$OldVersion'"
Write-Host "  Nieuwe versie : $Version -> in 'main' (tag $Version)"
Write-Host "  Develop       : klaar voor volgende ontwikkeling"
Write-Host ""
Write-Host "  Bekijk        : ${originUrl}/releases"
Write-Host ""
