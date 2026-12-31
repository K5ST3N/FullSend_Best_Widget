# FullSend_Best_Widged

Best Homescreen and Tools for EDGE TX

FPV cockpit widget and matching dark theme for EdgeTX. Built for the RadioMaster GX15 Max (480x320, touch), running EdgeTX 2.12.2 and Betaflight drones.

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

File: `Tools/SCRIPTS/TOOLS/FullSendPack.lua`, at the top.

```lua
local ALL = { { "A", "MY PACK 1300", 4 }, { "B", "MY PACK 650", 6 } }
local MODELS = { ["MY DRONE"] = "A", ["MY WHOOP"] = "AB" }
```

- `ALL`: one letter, the name and how many of them you have.
- `MODELS`: which letters belong to which drone, up to four.
- Do not change a letter later, the history of the pack depends on it.
- The drone also needs `pack = true` in `SETUP`.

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
