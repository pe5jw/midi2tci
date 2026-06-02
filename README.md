# midi2tci - PE5JW fork

MIDI controller brug voor ExpertSDR via het TCI-protocol.

Gebaseerd op [ftl/midi2tci](https://github.com/ftl/midi2tci) door Florian Thienel (DL3NEY).
Zie [CHANGELOG.md](CHANGELOG.md) voor een overzicht van alle wijzigingen.

## Wat doet het

midi2tci vertaalt MIDI-berichten van een hardware controller (Arduino, Behringer, Korg, ...)
naar TCI-commando's voor ExpertSDR / HPSDR-gebaseerde software.

```
Arduino MIDI controller --> midi2tci --> TCI websocket --> ExpertSDR
```

## Snel starten

### Windows - automatische installatie

```powershell
PowerShell -ExecutionPolicy Bypass -File .\Install-Midi2TCI.ps1
```

De installer regelt automatisch: Git, Go, MSYS2, rtmidi library, compilatie en een startmenu-snelkoppeling.

### Handmatig bouwen (Windows)

Vereisten: Go >= 1.19, Git, MSYS2 met `mingw-w64-x86_64-toolchain` en `mingw-w64-x86_64-rtmidi`.

```powershell
PowerShell -ExecutionPolicy Bypass -File .\build.ps1
```

### Handmatig bouwen (Linux/macOS)

Vereisten: Go >= 1.19, Git, gcc, librtmidi-dev.

```bash
chmod +x build.sh
./build.sh
```

Beide scripts doen automatisch:
1. `git clone` van ftl/midi2tci en ftl/tci
2. Patches toepassen uit de `patches/` map
3. `go build` met de juiste CGo-instellingen

## Configuratie

### Grafische editor (aanbevolen)

Open `midi2tci-config-gui.html` in een browser.
- Klik de oranje knop naast een mapping voor MIDI learn
- Beweeg of druk de control op je controller
- Channel, key en trigger-type worden automatisch ingevuld
- Download de config.json via de knop rechtsboven

### Learn-modus (command line)

```
midi2tci learn --config config.json
```

Interactieve modus: beweeg een control, druk Enter, typ de functienaam.

### Handmatig

Kopieer `config.example.json` naar `config.json` en pas aan:

```json
{
    "port_number": 0,
    "tci_address": "192.168.8.141:40001",
    "mappings": [
        {
            "type": "vfo",
            "channel": 0,
            "key": 65,
            "trx": 0,
            "vfo": "VFOA",
            "options": {
                "control": "encoder",
                "step": "100",
                "speed": "static"
            }
        },
        {
            "type": "mox",
            "channel": 0,
            "key": 67,
            "trx": 0,
            "options": {
                "trigger": "cc",
                "momentary": "true"
            }
        }
    ]
}
```

## Mapping types

### Knoppen (NoteOn of ControlChange)

| Type | Functie | Opties |
|------|---------|--------|
| `mox` | PTT / zenden aan-uit | `trigger`, `momentary` |
| `tune` | Tune aan-uit | `trigger` |
| `mute` | Mute aan-uit | `trigger` |
| `enable_rx` | Ontvanger aan-uit | `trigger` |
| `enable_rit` | RIT aan-uit | `trigger` |
| `enable_xit` | XIT aan-uit | `trigger` |
| `enable_split` | Split aan-uit | `trigger` |
| `send_cw` | CW tekst sturen | |
| `stop_cw` | CW stoppen | |

### Draaiknoppen (Encoder of Poti)

| Type | Functie | Opties |
|------|---------|--------|
| `vfo` | VFO afstemmen | `control`, `direction`, `step`, `speed`, `trx`, `vfo` |
| `volume` | Hoofdvolume | `control`, `direction` |
| `drive` | TX vermogen | `control`, `direction`, `trx` |
| `filter` | Filter instelling | `control`, `direction`, `trx` |
| `filter_width` | Filterbreedte | `control`, `direction`, `trx` |
| `rx_volume` | RX volume | `control`, `direction`, `trx`, `vfo` |
| `rx_balance` | RX balans | `control`, `direction`, `trx`, `vfo` |
| `rit` | RIT offset | `control`, `direction`, `trx` |
| `xit` | XIT offset | `control`, `direction`, `trx` |
| `cw_speed` | CW snelheid | `control`, `direction` |

### Opties uitleg

| Optie | Waarden | Standaard |
|-------|---------|-----------|
| `trigger` | `noteon`, `cc` | `noteon` |
| `momentary` | `true`, `false` | `false` (toggle) |
| `control` | `encoder`, `poti` | `encoder` |
| `direction` | `default`, `reverse` | `default` |
| `step` | Hz als getal | `1` |
| `speed` | `dynamic`, `static` | `dynamic` |

## Starten

```
midi2tci list                          # beschikbare MIDI-poorten tonen
midi2tci learn --config config.json   # mappings interactief leren
midi2tci --config config.json         # starten
midi2tci --config config.json --trace # starten met MIDI debug output
```

## MIDI-poort kiezen

```json
{ "port_number": 1, "port_name": null }
```

Of op naam (handiger als poortnummer wisselt):
```json
{ "port_number": -1, "port_name": "Arduino MIDI" }
```

## Bekende beperkingen

- ExpertSDR stuurt `tx_frequency` zonder TRX-index; de patch in `patches/tci-notify-fix.patch`
  corrigeert dit. Zonder patch verschijnt `cannot emit message tx_frequency` in de log
  maar de VFO werkt gewoon.
- `tx_alc`, `tx_forward_power` en `swr` worden ontvangen maar genereren zonder patch
  "unknown incoming message" meldingen. Met patch worden ze stil verwerkt.

## Licentie

MIT - zie [LICENSE](https://github.com/ftl/midi2tci/blob/main/LICENSE) in de upstream repository.
