# Changelog

Alle wijzigingen t.o.v. de upstream repository [ftl/midi2tci](https://github.com/ftl/midi2tci).

## v0.1.1 (juni 2026)

Eerste getagde release. Bevat alle wijzigingen uit PE5JW-1 plus:

### v0.1.1
- Versienummer toegevoegd: `midi2tci version` toont nu het versienummer
- Build scripts zetten de versie via `-ldflags` in de executable
- GUI: versienummer in titel en header
- GUI: lijst met beschikbare MIDI-poorten, selecteerbaar
- GUI: live MIDI-monitor toont alle binnenkomende berichten met kleurcodering
- GUI: visuele draairichting-toggle voor VFO encoders
- VFO encoder vraagt huidige frequentie op bij verbinding (geen sprong naar 0 meer)
- Encoder snap-to-grid weggehaald
- Dynamische versterking verzacht (x2 ipv x5)
- Stap-opties: 25, 50, 100, 250, 500, 1000, 10000, 100000 Hz

## Versie PE5JW-1 (juni 2026)

### Nieuwe functies

**`drive` control type** (`pkg/ctrl/drive.go`)
Koppelt een poti of encoder aan het TX-uitgangsvermogen (0-100%).
Gebruik: `"type": "drive"` met optie `"control": "poti"` of `"encoder"`.

**Learn-modus** (`pkg/learn/`, `cmd/learn.go`)
Nieuw subcommando `midi2tci learn --config config.json`.
Beweeg een MIDI-control, druk Enter, typ de functienaam.
De mapping wordt direct opgeslagen in config.json.
- Detecteert automatisch NoteOn, ControlChange en Pitchbend
- Classificeert buttons, potis en encoders
- Idempotent: bestaande mappings worden bijgewerkt op key+type

**`trigger` optie voor buttons** (`pkg/ctrl/tx.go`, `cmd/root.go`)
Buttons kunnen nu ook op ControlChange reageren (naast NoteOn):
```json
"options": { "trigger": "cc" }
```

**`momentary` optie voor MOX** (`pkg/ctrl/tx.go`)
PTT-gedrag: NoteOn/CC-aan zet TX aan, NoteOff/CC-uit zet TX uit:
```json
"options": { "trigger": "cc", "momentary": "true" }
```

**`cfg.Write` / `cfg.WriteFile`** (`pkg/cfg/cfg.go`)
De config-package kan nu configuraties terugschrijven naar JSON.

### Bug fixes

**`ftl/tci` library: `tx_frequency` format mismatch** (`patches/tci-notify-fix.patch`)
ExpertSDR stuurt `tx_frequency:14074900;` (1 argument) maar de library verwacht
`tx_frequency:0,14074900;` (trx + frequency, 2 argumenten).
Fix: automatische detectie van 1- of 2-argument formaat.
Foutmelding was: `cannot emit message tx_frequency:...: invalid argument index 1`

**`ftl/tci` library: onbekende ExpertSDR berichten** (`patches/tci-notify-fix.patch`)
ExpertSDR stuurt `tx_alc`, `tx_forward_power` en `swr` die de library
niet kende en als "unknown incoming message" logde.
Fix: drie nieuwe cases + listener-interfaces (`TXALCListener`, `TXForwardPowerListener`, `SWRListener`).

### Hulpbestanden

- `Install-Midi2TCI.ps1` - volledig automatische Windows 11 installer
- `midi2tci-config-gui.html` - grafische configuratie-editor met MIDI learn
- `build.ps1` - Windows build script
- `build.sh` - Linux/macOS build script
- `config.example.json` - voorbeeldconfiguratie voor Arduino + ExpertSDR

### Upstream aanpassingen

- `example_config.json`: `drive` mapping toegevoegd als voorbeeld
