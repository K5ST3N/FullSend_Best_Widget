# FullSend_Best_Widged

Best Homescreen and Tools for EDGE TX

FPV cockpit widget and matching dark theme for EdgeTX. Built for the RadioMaster GX15 Max (480x320, touch), running EdgeTX 2.12.2 and Betaflight drones.

## Screenshots

| | |
|---|---|
| ![Cockpit, ready](Screenshots/cockpit_ready.png)<br>Cockpit, ready to arm | ![Cockpit, armed](Screenshots/cockpit_armed.png)<br>Cockpit, armed |
| ![Touch menu](Screenshots/menu.png)<br>Touch menu, long press on the cockpit | ![VTX](Screenshots/vtx.png)<br>VTX channel and power |
| ![Betaflight](Screenshots/betaflight.png)<br>Betaflight PIDs, rates, filters, OSD | ![Channels](Screenshots/channels.png)<br>Free channel for the next pilot |
| ![Packs](Screenshots/packs.png)<br>Battery packs | ![Flight log](Screenshots/flightlog.png)<br>Flight log |
| ![Finder](Screenshots/finder.png)<br>Drone finder | ![Light](Screenshots/light.png)<br>Gimbal LEDs |

Rendered on a PC with sample data.

## What is inside

| Folder | Content |
|---|---|
| [Widget](Widget) | Cockpit widget for the home screen |
| [Tools](Tools) | VTX, finder, flight log, channels, packs, Betaflight and gimbal LEDs |
| [Data](Data) | Theme, images, welcome sound and example models |

## Quick start

1. Back up your SD card.
2. Connect the radio in USB storage mode.
3. Copy the content of `Widget` and `Tools` to the SD card, and from `Data` only what you want.
4. Add the widget `FullSend` to a screen.

## Make it yours

Open the `.lua` files with any text editor, such as Notepad++ or VS Code. After every change, copy the file to the SD card, delete the old `.luac` file next to it and restart the radio.

### 1. Your drones

File: `Widget/WIDGETS/FullSend/main.lua`, table `SETUP` near the top. Add one line per drone. The name must be **exactly** the model name on your radio.

```lua
["MY DRONE"] = { sb = true, sd = true, pre = true, pack = true },
```

| Setting | Meaning |
|---|---|
| `sb = true` | Switch SB must be in the middle to arm |
| `sd = true` | SD down blocks arming |
| `sd = "rescue"` | SD must be in the middle to arm (GPS rescue is up) |
| `pre = true` | The drone needs a prearm switch |
| `pack = true` | Show the battery list for this drone |

Leave out what you do not need. `["MY DRONE"] = {},` works too. A drone without a line still works with the defaults. SB down and SF down always count as "not ready".

This table only controls what the cockpit **shows**. It does not change your switches or Betaflight.

### 2. Your switches

The cockpit expects arm on **SF** (down = armed), modes on **SB** and failsafe or GPS rescue on **SD**. If yours are different, change `"sf"`, `"sb"` and `"sd"` in `main.lua`, and the hint texts such as `"SF hoch"` in the function `check`.

### 3. Battery warnings

File: `main.lua`, function `limits`. The numbers are volts per cell: first the low warning, then the critical one. The first line is for 1S, the second for everything else.

```lua
if w.cells == 1 then return 3.4, 3.2 end
return 3.5, 3.3
```

The cell count is detected automatically. If it is wrong, set the widget option `Zellen` to your cell count.

### 4. Your battery packs

The packs in this repo are only examples, replace them with your own. File: `Tools/SCRIPTS/TOOLS/FullSendPack.lua`, at the top.

**Step 1: list your packs in `ALL`.** Each entry is one letter, a name and how many of them you have.

```lua
local ALL = { { "A", "PACK 1300 6S", 4 }, { "B", "PACK 650 3S", 6 } }
```

This gives you `PACK 1300 6S #1` to `#4` and `PACK 650 3S #1` to `#6`. Put the same numbers on your real packs with a sticker.

**Step 2: tell each drone which packs fit, in `MODELS`.** Use the exact model name and up to four letters.

```lua
local MODELS = { ["MY DRONE"] = "A", ["MY RACER"] = "B", ["MY OTHER DRONE"] = "AB" }
```

**Step 3: turn the list on for the drone.** Set `pack = true` for it in `SETUP`, see [Your drones](#1-your-drones).

Good to know:

- Keep names short, up to about 13 characters, so they fit into the cockpit header.
- To add packs later, raise the number or add a new letter.
- Never change or reuse a letter, the history of the pack depends on it.
- Drones that share a letter share the history of these packs.
- To start from zero, delete `/LOGS/akkus.csv` and the `/LOGS/akku_*.txt` files on the SD card.
- No pack list wanted, for example for whoops? Leave out `pack = true`. The first menu tile then becomes a reset button for a new pack.

### 5. Menu tiles

File: `main.lua`, table `MENU`. Change the order or remove tiles. Keep `AKKUS` first and `COCKPIT` last. There is room for 9 tiles.

### 6. Video channels

The channel helper only suggests 5725 to 5875 MHz. Change this in the function `legal` in `FullSendChan.lua`. Check what is allowed in your country.

### 7. Gimbal LEDs

No editing needed. Open the tool **7 LICHT** on the radio and pick colors and effects. It was made for the two rings of 10 LEDs on the GX15 Max.

### 8. Colors, images and sound

| What | Where | Size |
|---|---|---|
| Theme colors | `Data/THEMES/FULLSEND/theme.yml` | |
| Theme background | `Data/THEMES/FULLSEND/background.png` | 480x320 |
| Start and shutdown screen | `Data/IMAGES/splash.png`, `shutdown.png` | 480x320 |
| Drone pictures | `Data/IMAGES`, select them in the model settings | 192x114 |
| Welcome sound | `Data/SOUNDS/en/SYSTEM/hello.wav` | |
| Blue in the widget and tools | search for `lcd.RGB(64, 160, 255)` in the `.lua` files | |

### 9. Language

The on-screen text is German. Translate the text between the quotes in the `.lua` files. Keep the `TNS|` and `|TNE` parts in the first line of the tools, EdgeTX needs them for the name.

### Sensors

The cockpit needs telemetry from your drone. These sensors must exist in the model, use "Discover new sensors" once with the drone connected: `RxBt`, `Curr`, `Capa`, `FM`, `RQly`, and for GPS drones `GPS`, `Sats` and `GAlt`. If the drone sends little telemetry, set the widget option `Ansicht` to 2.

Use at your own risk. Always test with the props off first.
