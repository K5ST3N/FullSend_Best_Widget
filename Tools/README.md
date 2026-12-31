# FullSend tools

Touch tools for EdgeTX. Open them from the widget menu (long press on the cockpit) or from SYS > Tools.

| Tool | File | What it does |
|---|---|---|
| 1 VTX | `FullSendVTX.lua` | Change video channel and power of the connected Betaflight drone |
| 2 FINDER | `FullSendFinder.lua` | Find a lost drone: signal beeper and last GPS position as QR code |
| 3 FLUGBUCH | `FullSendLog.lua` | Flight log per drone |
| 4 KANÄLE | `FullSendChan.lua` | Find a free video channel for the next pilot |
| 5 AKKUS | `FullSendPack.lua` | Battery log per pack |
| 6 BETAFLIGHT | `FullSendBF.lua` | PIDs, rates, filters and OSD |
| 7 LICHT | `FullSendLight.lua` | Colors and effects of the gimbal LEDs |

## Install

Copy the `SCRIPTS` folder to the SD card. If there is an old `.luac` file next to a script, delete it.

For the gimbal LEDs, also add a global function: switch `ON`, function `RGB LED`, script `send`.

## Good to know

- The on-screen text is German.
- VTX and BETAFLIGHT need an ExpressLRS or Crossfire link with telemetry.
- FINDER (GPS position), FLUGBUCH and AKKUS use data that the FullSend widget saves.
- VTX: `SENDEN` changes the drone only. `MIT BRILLE` also sends the channel to an ExpressLRS backpack in the goggles, this is not tested with real goggles yet. Both turn off VTX Admin in ExpressLRS, otherwise it would overwrite the channel on the next connect.
- KANÄLE only suggests channels from 5725 to 5875 MHz.
- BETAFLIGHT is made for MSP API 1.46 to 1.48. It saves the old values to `/LOGS` before every write. Only change settings with the props off.
- AKKUS: the packs are only examples. How to enter your own: [Your battery packs](../README.md#4-your-battery-packs).
