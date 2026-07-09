# midi2tci - PE5JW fork  `v0.1.1`

MIDI controller brug voor ExpertSDR via het TCI-protocol.

Gebaseerd op [ftl/midi2tci](https://github.com/ftl/midi2tci) door Florian Thienel (DL3NEY).
Zie [CHANGELOG.md](CHANGELOG.md) voor wijzigingen.

## Scripts in deze repo

| Script | Doel |
|--------|------|
| `setup.ps1` | Eenmalig: installeert Git, Go, MSYS2, MinGW, rtmidi (Administrator) |
| `build.ps1` | Compileert midi2tci.exe lokaal (geen git operaties) |
| `github.ps1` | Bouwt + pusht naar `develop` branch op GitHub |
| `release.ps1 -Version vX.Y.Z` | Promoveert develop naar main, met backup van oude main |
| `midi2tci-config-gui.html` | Browser-configurator met MIDI learn en live monitor |

## Eerste keer

```powershell
# 1. Clone deze repo
git clone https://github.com/PE5JW/midi2tci.git
cd midi2tci

# 2. Eenmalig: dependencies installeren (Administrator)
PowerShell -ExecutionPolicy Bypass -File .\setup.ps1

# 3. Bouwen
.\build.ps1
```

Het resultaat staat in `.\bin\`: `midi2tci.exe`, `midi2tci-config-gui.html`, `config.json`.

## Dagelijks ontwikkelen

```powershell
# Wijziging aan een patch of de GUI? Test lokaal:
.\build.ps1

# Tevreden? Upload naar develop branch:
.\github.ps1 -Message "fix: encoder gevoeligheid"

# Klaar voor release? Promoveer develop naar main:
.\release.ps1 -Version v0.1.2
```

## Wat doet release.ps1?

1. Maakt branch `release/v0.1.1` aan vanaf de huidige `main` (backup)
2. Bumpt `VERSION` bestand op `develop` naar de nieuwe versie
3. Merget `develop` in `main` (no-fast-forward, dus duidelijke historie)
4. Maakt tag `v0.1.2` aan op main
5. Pusht develop, main, backup branch en tag naar origin

Bij de volgende release wordt `v0.1.2` weer naar `release/v0.1.2` gebackupt.
Zo blijft elke release-versie als losse branch beschikbaar.

## Hoe werkt het bouwen?

`build.ps1` doet niet meer dan dit:

1. Toolchain check (Go, Git, GCC, rtmidi)
2. Clone `ftl/midi2tci` naar `src/midi2tci/` als die er niet is
3. Clone `ftl/tci` v0.3.1 naar `src/tci-patched/` als die er niet is
4. Pas `patches/midi2tci.patch` en `patches/tci-notify-fix.patch` toe
5. `go.mod` replace naar lokale tci-patched
6. `go build` met `-ldflags "-X cmd.version=v0.1.1"`

De `src/` en `bin/` mappen staan in `.gitignore` en worden nooit gecommit.

## Configuratie

Open `midi2tci-config-gui.html` in Chrome of Edge. Klik op "MIDI verbinden" rechtsboven.
De zijbalk toont alle MIDI invoer poorten en live alle binnenkomende berichten.
Klik op de oranje knop naast een mapping om MIDI learn te activeren.
Download de gegenereerde `config.json` en plaats die naast `midi2tci.exe`.

Zie [CHANGELOG.md](CHANGELOG.md) voor alle mapping types en opties.

## Starten

```
midi2tci.exe version                       # versie tonen
midi2tci.exe list                          # MIDI poorten
midi2tci.exe learn --config config.json
midi2tci.exe --config config.json
```
