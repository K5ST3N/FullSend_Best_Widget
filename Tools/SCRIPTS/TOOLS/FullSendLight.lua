local toolName = "TNS|7 LICHT|TNE"
-- Gimbal LEDs: effect and colour on the ground and in flight. The light itself is made by
-- /SCRIPTS/RGBLED/send.lua (global function RGB LED); this tool only changes its settings.

local FILE = "/LOGS/licht.txt"
local EFFECTS = { "AUS", "RUHIG", "ATMEN", "WELLE", "KOMET", "STICKS", "AKKU", "FUNKELN" }
local NOTE = { "Licht aus", "Durchgehend an", "Wird langsam heller und dunkler", "Läuft weich im Kreis",
  "Heller Punkt mit Schweif", "Licht folgt deinen Sticks", "Links Akku, rechts Signal", "Glitzert zufällig" }
local COLORS = { "BLAU", "EIS", "TÜRKIS", "GRÜN", "WEISS", "ROT", "LILA", "BUNT" }
local C, SW, light, cfg
local tab, items, focus, saveAt = 0, {}, 1, nil

local function pack()
  local v = 0
  for i = 1, 7 do v = v * 10 + cfg[i] end
  return v
end

local function store()
  saveAt = nil
  local f = io.open(FILE, "w")
  if not f then return end
  io.write(f, tostring(pack()) .. "\n")
  io.close(f)
end

local function init()
  C = { bg = lcd.RGB(11, 13, 17), panel = lcd.RGB(24, 29, 36), txt = lcd.RGB(240, 243, 248),
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255), red = lcd.RGB(255, 60, 50) }
  SW = { lcd.RGB(40, 90, 255), lcd.RGB(120, 190, 255), lcd.RGB(0, 220, 170), lcd.RGB(0, 210, 60),
    lcd.RGB(250, 245, 235), lcd.RGB(255, 40, 40), lcd.RGB(160, 60, 255) }
  local chunk = setRGBLedColor and loadScript("/SCRIPTS/RGBLED/send.lua")
  if not chunk then return end
  light = chunk()
  cfg = light.decode(light.load())
end

local function button(x, y, w, h, kind, val, label, on)
  items[#items + 1] = { x = x, y = y, w = w, h = h, kind = kind, val = val }
  lcd.drawFilledRectangle(x, y, w, h, on and C.blu or C.panel)
  if focus == #items then
    lcd.drawRectangle(x, y, w, h, C.txt)
    lcd.drawRectangle(x + 1, y + 1, w - 2, h - 2, C.txt)
  end
  if label then lcd.drawText(x + math.floor(w / 2), y + math.floor(h / 2) - 10, label, BOLD + CENTER + (on and C.bg or C.txt)) end
end

local function press(it)
  if not it then return end
  if it.kind == "tab" then tab = it.val return end
  if it.kind == "effect" then cfg[1 + tab] = it.val
  elseif it.kind == "color" then cfg[2 + tab] = it.val
  elseif it.kind == "warn" then cfg[7] = 1 - cfg[7]
  else cfg[it.kind] = math.max(1, math.min(5, cfg[it.kind] + it.val)) end
  setShmVar(9, pack())
  saveAt = getTime() + 50
end

-- the two rings as they look right now
local function rings()
  for side = 0, 1 do
    local cx = side == 1 and 390 or 442
    for i = 0, 9 do
      local n = side * 10 + i
      local a = (i / 10 + (side == 1 and 0.25 or 0.75)) * 2 * math.pi
      local function up(v) return math.floor(math.min(255, 24 + v ^ 0.6 * 8.4)) end   -- screen is darker than LEDs
      lcd.drawFilledCircle(cx + math.floor(18 * math.sin(a) + 0.5), 71 - math.floor(18 * math.cos(a) + 0.5), 4,
        lcd.RGB(up(light.r[n]), up(light.g[n]), up(light.b[n])))
    end
  end
end

local function level(x, kind, label)
  lcd.drawText(x, 240, label, SMLSIZE + C.dim)
  button(x, 256, 42, 36, kind, -1, "-")
  for i = 1, 5 do lcd.drawFilledRectangle(x + 48 + (i - 1) * 11, 264, 8, 20, i <= cfg[kind] and C.blu or C.panel) end
  button(x + 108, 256, 42, 36, kind, 1, "+")
end

local function draw()
  lcd.clear(C.bg)
  lcd.drawFilledRectangle(0, 36, LCD_W, 2, C.blu)
  lcd.drawText(12, 5, "LICHT", MIDSIZE + C.txt)
  items = {}
  if not cfg then
    lcd.drawText(240, 140, "Licht-Skript fehlt auf der SD-Karte", CENTER + C.red)
    return
  end
  button(12, 48, 164, 42, "tab", 0, "AM BODEN", tab == 0)
  button(182, 48, 164, 42, "tab", 2, "IM FLUG", tab == 2)
  rings()
  for i, t in ipairs(EFFECTS) do
    button(12 + ((i - 1) % 4) * 115, 100 + math.floor((i - 1) / 4) * 42, 111, 38, "effect", i, t, cfg[1 + tab] == i)
  end
  for i, t in ipairs(COLORS) do
    local x, on = 12 + (i - 1) * 57, cfg[2 + tab] == i
    button(x, 188, 54, 44, "color", i)
    if i < 8 then lcd.drawFilledRectangle(x + 5, 193, 44, 16, SW[i])
    else for k = 1, 4 do lcd.drawFilledRectangle(x + 5 + (k - 1) * 11, 193, 11, 16, SW[({ 6, 4, 1, 7 })[k]]) end end
    lcd.drawText(x + 27, 212, t, SMLSIZE + CENTER + (on and C.txt or C.dim))
    if on then lcd.drawFilledRectangle(x, 229, 54, 4, C.blu) end
  end
  level(12, 5, "HELLIGKEIT")
  level(176, 6, "TEMPO")
  lcd.drawText(340, 240, "WARNBLINKEN", SMLSIZE + C.dim)
  button(340, 256, 128, 36, "warn", 0, cfg[7] == 1 and "AN" or "AUS", cfg[7] == 1)
  lcd.drawText(12, 298, NOTE[cfg[1 + tab]], SMLSIZE + C.dim)
  lcd.drawText(LCD_W - 12, 298, saveAt and "..." or "Gespeichert", SMLSIZE + RIGHT + C.dim)
end

local function run(event, touch)
  if event == EVT_VIRTUAL_EXIT then
    if saveAt then store() end
    setShmVar(10, 0)
    return 1
  end
  if event == EVT_TOUCH_TAP and touch then
    for i, it in ipairs(items) do
      if touch.x >= it.x and touch.x < it.x + it.w and touch.y >= it.y and touch.y < it.y + it.h then
        focus = i
        press(it)
        break
      end
    end
  elseif #items > 0 then
    if event == EVT_VIRTUAL_NEXT then focus = focus % #items + 1
    elseif event == EVT_VIRTUAL_PREV then focus = (focus - 2) % #items + 1
    elseif event == EVT_VIRTUAL_ENTER then press(items[focus]) end
  end
  if light then
    setShmVar(10, tab == 2 and getTime() or 0)
    light.run()                                 -- EdgeTX pauses the light script while a tool is open
    if saveAt and getTime() >= saveAt then store() end
  end
  draw()
  return 0
end

return { init = init, run = run }
