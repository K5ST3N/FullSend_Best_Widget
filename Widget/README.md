# FullSend widget

Cockpit widget for EdgeTX color radios with a 480x320 touch screen.

- Arm state, flight mode and failsafe from Betaflight telemetry
- Cell voltage, flight time, signal and GPS
- Flight log on the SD card (`/LOGS/fullsend.csv`)
- Long press opens a touch menu

## Install

1. Copy the `WIDGETS` folder to the SD card of the radio.
2. Add the widget `FullSend` to a screen, full screen works best.

## Options

| Option | Values |
|---|---|
| `Zellen` (cells) | 0 = automatic, 1 to 6 = fixed cell count |
| `Ansicht` (view) | 0 = GPS, 1 = standard, 2 = little telemetry |

## Good to know

- The on-screen text is German.
- The menu tiles start the scripts from the [Tools](../Tools) folder. Copy them too, or the tiles only show a "missing" message.
- Settings per drone are in the `SETUP` table at the top of `main.lua`. The names must match your model names.
