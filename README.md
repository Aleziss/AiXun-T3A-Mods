# AiXun T3A Mods

Unofficial mods for the AiXun T3A soldering station, firmware 1.37. The station finally beeps when the iron is ready.

![Buzzer menu, Info screen and main screen](docs/screens.png)

*Screens rendered by running the modified firmware in a simulator.*

![My T3A running the mods](docs/20261228_063148.jpg)
![My T3A running the mods](docs/20261228_054743.jpg)

*Actual code running on my own T3A station.*

## Compatibility

| | |
|---|---|
| Station | **AiXun T3A only. Not the T3AS, not the T3B.** |
| Firmware | **1.37 only** |
| Tested on | One T3A, **hardware 1.02**, bootloader 1.04, T245 handle, Windows 11, Python 3.13 |

Your hardware version is in *Set > Info*. Other versions have not been tested. The simulated screens above show 1.00, which is the default value in the firmware.

## Warning

This project is not affiliated with AiXun. It modifies the firmware of a device that heats up to 500 °C and runs from mains power. It comes with **no warranty**, you use it at your own risk, and it may void the warranty of your station.

If a bad firmware stops the station from starting, USB recovery may not be possible. You would then have to open the station and use an SWD programmer such as an ST-Link.

Stay next to the station the first time you use it, and check that the temperature settles normally.

## What it does

- **Beep at temperature:** two very short beeps when the tip gets within 5 °C of the set temperature, after you lift the iron or change the setting. It works both ways: heating up to 400 °C or cooling down to 260 °C. It does not beep again while you solder.
- **Short key ticks:** the keys and the knob make a 20 ms tick instead of a 150 ms beep, and every knob step is heard, even when you turn it fast.
- **Buzzer menu:** `OFF`, `ON`, `TMP` or `DEF` in *Set > Buzzer*. `ON` and `TMP` play a preview.
- **No lost knob steps:** the stock firmware skips steps when you turn the knob fast: several steps can change the temperature by only 5 °C. Every step now counts, in the temperature setting and in the menus.
- **Screen wake-up:** when *Screen Rest* has turned the screen off, any button or the knob turns it back on for 30 seconds. The first press changes nothing else, and the heater stays off. The stock firmware stays dark until you lift the iron, although the buttons still act on the menus.
- **Real temperature:** while the tip heats up or cools down, the stock main screen is 10 °C ahead of it. With a setting of 350 °C, it already shows 350 when the tip is at 340. It now shows the measured temperature with light smoothing, never more than 3 °C behind, so you can see the tip cool down on a big ground plane. Within 1.5 °C of the set temperature, it shows the set temperature. The graph screen still shows the raw value.
- **Readable font:** sans-serif text and new °C and °F symbols.
- **Your own boot logo** (optional).
- **Info screen:** shows `1.37 VA2CST`, the version of the mods and the installed mods.

The mods do not change the temperature control.

### Sounds

| Sound | Meaning |
|---|---|
| Tick | Key or knob |
| 1 beep | The iron leaves or returns to the stand, or enters another state (stock) |
| **2 very short beeps** ("O-K") | **The tip has reached the set temperature** |

### Buzzer menu

| Display | Keys, iron in or out | Temperature reached |
|---|---|---|
| `OFF` | no | no |
| `ON` | yes | yes |
| `TMP` | no | yes |
| `DEF` | yes, with the original longer beep | no |

`DEF` sounds the same as the stock firmware.

## Install

You need Python 3, a USB **data** cable, and the official `JC_M_T3A_1.37.bin`. This project does not include it: get it from [aixun-updates](https://aixun-updates.github.io/) and put it in this folder.

On Windows, type `py` instead of `python`.

**1. Install the Python modules**

```
python -m pip install -r requirements.txt
```

**2. Create the modified firmware**

```
python build.py JC_M_T3A_1.37.bin
```

This creates `JC_M_T3A_1.37_mods.bin`. The script refuses any other file than the official 1.37.

To change the boot logo, add one of these options:

```
python build.py JC_M_T3A_1.37.bin --logo my_logo.png
python build.py JC_M_T3A_1.37.bin --logo-text "MY CALL"
```

The logo is scaled to fit 200 x 63 pixels on a dark blue background. A wide PNG with a transparent background works best. The script saves a preview so you can check it before flashing. Without these options, the original logo stays.

`--stock-font` keeps the original AiXun font.

**3. Prepare the station**

Set *Screen Rest* to `OFF` and put the iron in its stand. Turn the station on and connect the USB cable. Then check the connection, which writes nothing:

```
python tools/t3xupdate_win.py --check
```

You should see `JC_User`.

**4. Flash the official firmware first**

This proves that the tool works with your station before you flash anything modified.

```
python tools/t3xupdate_win.py JC_M_T3A_1.37.bin
```

Do not unplug anything until you see `Update successful`. The blue screen with `升级中...` is normal: it means "Updating...". The tool also waits 15 seconds before it starts sending.

**5. Flash the modified firmware**

```
python tools/t3xupdate_win.py JC_M_T3A_1.37_mods.bin
```

## Check that it works

1. The Info screen shows `1.37 VA2CST` and the list of mods.
2. *Set > Buzzer* is `ON` or `TMP`.
3. Let the iron cool down in its stand, then lift it. You should hear two very short beeps when it reaches the set temperature.
4. With the iron still out, lower the set temperature by 50 °C or more. You should hear them again when the tip has cooled down.
5. Watch the temperature for a minute or two. If it keeps rising past the set temperature, turn the station off.

## Troubleshooting

| Problem | What to do |
|---|---|
| Blue screen with `升级中...` | The station is waiting for a firmware. Run `--check`: if you see `JC_boot`, flash again. |
| The transfer stops with an error | Unplug USB **and** mains power for one minute, plug both back in, run `--check`, then flash again. |
| `No T3x found` | Try another USB cable, some only charge. Avoid USB hubs. |
| The screen stays black after a short power cut | The station can stay alive for about 10 seconds without power. Leave it off for a full minute. |
| No temperature beep | Set *Buzzer* to `ON` or `TMP`. |

The `升级中...` message is in the bootloader, which these mods do not touch.

## Going back to stock

```
python tools/t3xupdate_win.py JC_M_T3A_1.37.bin
```

The Buzzer setting is stored in the same place as before. The stock firmware shows `TMP` and `DEF` as `ON`.

## How it works

`build.py` adds about 1000 bytes of code to unused space in the firmware, and changes nineteen places in the stock code to use it. Addresses and design notes are in [docs/technical-notes.md](docs/technical-notes.md). The source is in [src/t3a_patch.S](src/t3a_patch.S).

This repository contains no AiXun firmware and no AiXun logo. Please do not add any in issues or pull requests.

## Credits

- [c0d3z3r0](https://github.com/c0d3z3r0) (Michael Niewöhner) for [aixun_t3a_rev](https://github.com/c0d3z3r0/aixun_t3a_rev), the reverse engineering that made this possible, and for [aixun_t3x_updater](https://github.com/c0d3z3r0/aixun_t3x_updater), on which `tools/t3xupdate_win.py` is based.
- [aixun-updates](https://aixun-updates.github.io/) for the firmware list.
- [DejaVu fonts](https://dejavu-fonts.github.io/) for the glyphs.
- Mods by VA2CST (Claude Perreault), developed with the help of Claude (Anthropic).

## License

GPL-2.0-or-later, see [LICENSE](LICENSE). The font glyphs have [their own license](docs/FONT-LICENSE.txt).
