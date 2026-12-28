# Technical notes

Everything here is for `JC_M_T3A` **1.37** only. Other versions use other addresses.

The MCU is a GD32F303RCT6. The main firmware is loaded at `0x08010000`. The update file has a 0x100 byte header, with a Modbus CRC-16 of the rest of the file at offset 0x64.

## Hooks

| Address | Stock code | Now |
|---|---|---|
| `0x08012496` | displayed temperature, moved up to 10 °C towards the target | always the value at the pointer below |
| `0x08012530` | pointer to the measured temperature | pointer to the smoothed one |
| `0x08012f96`, `0x08012fae` | copy the step counter | add 1 to the steps handled |
| `0x0801871e`, `0x08018740` | set temperature + or - 5 | `knob_up`, `knob_down` |
| `0x08013436` | `bl do_beep`, every 1 ms (SysTick) | `beep_reached` |
| `0x08015fc2` | iron state beep of the graph screen | beep type 6 instead of 1 |
| `0x08016a4a` | Buzzer label after a language change | `buzzer_label` |
| `0x08016ee8` | Buzzer ON/OFF toggle | `buzzer_next` |
| `0x080189be`, `0x08018a4c`, `0x08018a5e`, `0x08018ab2` | iron state beeps of the main screen | beep type 7 instead of 1 |
| `0x080196d0` | `set_beep_type` | `beep_gate` |
| `0x08019dae` | version text of the Info screen | `info_version` |
| `0x08019ff6` | Buzzer label at power-up | `buzzer_label` |
| `0x0801a1de` | beep at power-up | beep type 4 instead of 1 |
| `0x0801a1fa` | main loop, after the buttons are read | `rest_wake` |

The new code starts at `0x08039b00`, in the 0xFF padding at the end of the image. The file size does not change.

## Stock variables

| Address | Type | Content |
|---|---|---|
| `0x200000a0` | u8 | iron state: 0 heating, 1 Eco, 2 standby, 3 Screen Rest, 4 no iron or low supply |
| `0x200000f8` | u8 | handle: 1 T12, 2 T245, 3 T936A, 4 T936B |
| `0x20000108` | u16 | user set temperature, first field of the settings |
| `0x20000146` | u8 | Buzzer setting |
| `0x20001df6` | u16 | active target temperature |
| `0x20001e4e` | u16 | measured tip temperature |
| `0x20001d2a` | u8 | button event, 0 = none |
| `0x20001d2b` | u8 | rotary event, 0 = none |
| `0x200000ac`, `0x200000b0` | u32 | knob step counters, one per direction |
| `0x20000178`, `0x2000017c` | u32 | knob steps already handled by the main loop |
| `0x20001e0c` | u8 | iron state last seen by the graph screen |
| `0x2000009c` | ptr | beep being played, 0 = none |

## Design choices

- **Beep condition:** iron state 0, active target equal to the set temperature, tip at the set temperature within 5 °C for 200 ms. Comparing the two targets avoids a false beep just after the iron is lifted, while the standby target is still active.
- **Changing the setting:** a new set temperature arms the beep again only if the tip is more than 5 °C away from it. The direction, heating or cooling, is stored at that moment, so an overshoot does not prevent the beep. One second without a change is required, so that turning the knob does not beep at every step.
- **Buzzer setting:** the stock code only tests this byte for zero, so the values 2 (`TMP`) and 3 (`DEF`) are saved and restored by the stock code and shown as `ON` by the stock firmware.
- **Beep patterns:** a pattern is a list of (duration in ms, on or off) pairs that ends with a zero. The stock code uses type 1 for almost everything. It now plays a tick, except for the iron state and the power-up beep, which keep the 150 ms beep.
- **Beeps are never cut short:** the stock `set_beep_type` drops the current beep when the buzzer is OFF, which could leave the output on. `beep_gate` refuses the new beep instead.
- **Displayed temperature:** the stock function at `0x0801247c` returns the target when the tip is within 10 °C of it, else the measured value moved 10 °C towards the target. The branch at `0x08012496` is now unconditional, and the pointer at `0x08012530` leads to a smoothed value: a 512 ms average, kept within 3 °C of the measured one, that snaps to the target within 1.5 °C. The regulation, the beep and the graph screen do not use it.
- **Lost knob steps:** the stock main loop only checks whether a step counter changed, not by how much, so all the steps made during one pass count as one. It now handles one step per pass, and the set temperature takes all the waiting steps in one redraw. Steps made to wake the screen are dropped.
- **Iron state beeps:** the main and graph screens each remember the last iron state they saw, and beep when it differs. In the stock firmware, opening one of them after a change asks for a second beep, which the 150 ms key beep hides. With short ticks it would be heard, so types 6 and 7 play the 150 ms beep only once per change.
- **Knob ticks:** the stock main loop asks for one beep per pass, so steps made during a screen redraw are silent. The ticks now follow the step counters every 1 ms, with at most two waiting.
- **Screen wake-up:** the backlight is PB12, active low. In Screen Rest the stock firmware only turns it back on when the iron is lifted.
- **RAM:** the variables are at `0x20005000`, above the stock stack. The stock startup code does not clear this area, so a magic value is used.

## Bitmaps

| Address | Content |
|---|---|
| `0x08020348` | 8 x 16 font, ASCII 32 to 126, 1 bit per pixel |
| `0x08020938` | 10 x 20 font |
| `0x08021810` | 12 x 24 font |
| `0x08026831` | 16 x 16 symbols, °C and °F at index 0 and 1 |
| `0x08026b11` | 20 x 20 symbols, °C and °F at index 54 and 55 |
| `0x08029e71` | 30 x 30 symbols, "Time" at 3 and 4, °C and °F at 5 and 6 |
| `0x08032b68` | boot logo, 8 byte header then 200 x 63 pixels in RGB565 |

## Changing the settings of the mods

Edit `TICK_MS`, `TEMP_MS`, `MARGIN_C`, `HOLD_MS` or `REST_WAKE_MS` in `src/t3a_patch.S`, then run `src/make_patch_data.py`. It needs the arm-none-eabi binutils, Pillow and the DejaVu fonts.

## What was tested

The code was first run in a simulator based on Unicorn: beep conditions while heating and cooling, all Buzzer modes, fast key presses, saving and restoring the setting, and the screens. It was then used on a real T3A, hardware 1.02, with a T245 handle.
