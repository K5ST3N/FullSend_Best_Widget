local toolName = "TNS|2 FINDER|TNE"
-- Find a lost drone: signal beeper (telemetry signal of the drone) and
-- last GPS position as a QR code for the phone.

local C, name, tab = nil, "", 1
local pos, qr, qrKey, qrAt, qrStep = nil, nil, "", -1000, nil
local avg, slow, nextBeep = nil, nil, 0

-- ---------- QR code, version 3-L, mask 0 (max. 53 characters) ----------
-- Built in small steps (one call per screen refresh), the cockpit widget may only use
-- a limited number of instructions at a time. step() returns the runs when finished.
local function makeQR(text)
  local N = 29
  local exp, log, d, gen, rem, m, runs = {}, {}, {}, { 1 }, {}, {}, {}
  local stage, k = 1, 0
  local bitAt, right = 0, N - 1
  local function mul(a, b)
    if a == 0 or b == 0 then return 0 end
    return exp[(log[a] + log[b]) % 255]
  end
  local function box(cx, cy, r)
    for dy = -r, r do
      for dx = -r, r do
        local px, py = cx + dx, cy + dy
        if px >= 0 and px < N and py >= 0 and py < N then
          local q = math.max(math.abs(dx), math.abs(dy))
          m[py][px] = q ~= 4 and (r == 2 and q ~= 1 or r == 4 and q ~= 2)
        end
      end
    end
  end
  local S = {}
  S[1] = function()                          -- tables, data: mode 4, length, bytes, padding
    local x = 1
    for i = 0, 254 do
      exp[i], log[x] = x, i
      x = x * 2
      if x > 255 then x = x ~ 0x11D end
    end
    local hi = 4
    local function nib(byte) d[#d + 1] = hi * 16 + (byte >> 4); hi = byte & 15 end
    nib(#text)
    for i = 1, #text do nib(string.byte(text, i)) end
    d[#d + 1] = hi * 16
    local pad = 0xEC
    while #d < 55 do d[#d + 1] = pad; pad = pad ~ 0xFD end
    return true
  end
  S[2] = function()                          -- generator for 15 error correction bytes
    for i = 0, 14 do
      local n = {}
      for g = 1, #gen + 1 do n[g] = (gen[g] or 0) ~ mul(gen[g - 1] or 0, exp[i]) end
      gen = n
    end
    for i = 1, 15 do rem[i] = 0 end
    return true
  end
  S[3] = function()
    for _ = 1, 11 do
      k = k + 1
      local f = d[k] ~ rem[1]
      for g = 1, 15 do rem[g] = (rem[g + 1] or 0) ~ mul(gen[g + 1], f) end
    end
    if k < 55 then return false end
    for i = 1, 15 do d[55 + i] = rem[i] end
    return true
  end
  S[4] = function()                          -- modules: m[y][x] true/false, fixed patterns first
    for y = 0, N - 1 do m[y] = {} end
    for i = 0, N - 1 do m[6][i] = i % 2 == 0; m[i][6] = i % 2 == 0 end
    box(3, 3, 4); box(N - 4, 3, 4)
    return true
  end
  S[5] = function()
    box(3, N - 4, 4); box(22, 22, 2)
    local fmt = 0x77C4
    local function bit(i) return (fmt >> i) & 1 == 1 end
    for i = 0, 5 do m[i][8] = bit(i) end
    m[7][8], m[8][8], m[8][7] = bit(6), bit(7), bit(8)
    for i = 9, 14 do m[8][14 - i] = bit(i) end
    for i = 0, 7 do m[8][N - 1 - i] = bit(i) end
    for i = 8, 14 do m[N - 15 + i][8] = bit(i) end
    m[N - 8][8] = true
    return true
  end
  S[6] = function()                          -- data in zigzag columns
    for _ = 1, 2 do
      if right == 6 then right = 5 end
      for v = 0, N - 1 do
        for j = 0, 1 do
          local px = right - j
          local py = ((right + 1) & 2) == 0 and N - 1 - v or v
          if m[py][px] == nil then
            local b = false
            if bitAt < 560 then b = (d[(bitAt >> 3) + 1] >> (7 - (bitAt & 7))) & 1 == 1 end
            bitAt = bitAt + 1
            if (px + py) % 2 == 0 then b = not b end
            m[py][px] = b
          end
        end
      end
      right = right - 2
      if right < 1 then k = -1 return true end
    end
    return false
  end
  S[7] = function()                          -- horizontal runs for fast drawing
    for _ = 1, 8 do
      k = k + 1
      if k >= N then return true end
      local from
      for px = 0, N do
        local on = px < N and m[k][px]
        if on and not from then from = px
        elseif not on and from then runs[#runs + 1] = { from, k, px - from }; from = nil end
      end
    end
    return false
  end
  return function()
    if S[stage]() then stage = stage + 1 end
    return stage > #S and runs or nil
  end
end

local function loadPos()
  local f = io.open("/LOGS/gps_" .. string.gsub(name, "%W", "_") .. ".txt", "r")
  if not f then return end
  local s = io.read(f, 80) or ""
  io.close(f)
  local la, lo, t = string.match(s, "^(%-?[%d%.]+),(%-?[%d%.]+),([%d%-: ]+)")
  if la then pos = { lat = tonumber(la), lon = tonumber(lo), at = t } end
end

local function init()
  C = { bg = lcd.RGB(11, 13, 17), panel = lcd.RGB(24, 29, 36), txt = lcd.RGB(240, 243, 248),
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255),
    yel = lcd.RGB(255, 216, 74), red = lcd.RGB(255, 60, 50), grn = lcd.RGB(110, 210, 120),
    off = lcd.RGB(40, 47, 57), wht = lcd.RGB(255, 255, 255), blk = lcd.RGB(0, 0, 0) }
  name = model.getInfo().name or "?"
  loadPos()
end

local function num(n)
  local v = getValue(n)
  return type(v) == "number" and v or 0
end

local function signal()
  if (getRSSI() or 0) <= 0 then return nil end
  local v = num("TRSS")                      -- what the radio hears: independent of our own power
  if v == 0 then
    local a, b = num("1RSS"), num("2RSS")
    v = a
    if b ~= 0 and (a == 0 or b > a) then v = b end
  end
  return v ~= 0 and v or nil
end

local function drawSignal(v)
  local M = math.floor(LCD_W / 2)
  if not v then
    lcd.drawText(M, 110, "KEIN SIGNAL", DBLSIZE + CENTER + C.red)
    lcd.drawText(M, 165, "Funke hoch halten und näher rangehen", CENTER + C.txt)
    lcd.drawText(M, 190, pos and "Letzte Position: oben auf GPS tippen" or "Ohne Akku sendet die Drohne nichts",
      SMLSIZE + CENTER + C.dim)
    return
  end
  local f = math.max(0, math.min(1, (avg + 110) / 80))
  local col = f > 0.66 and C.grn or (f > 0.33 and C.blu or C.dim)
  lcd.drawText(24, 92, tostring(math.floor(avg + 0.5)), XXLSIZE + col)
  lcd.drawText(170, 134, "dBm", MIDSIZE + C.dim)
  local d = avg - slow
  local t, tc = "GLEICH", C.dim
  if d > 1.5 then t, tc = "NÄHER", C.grn elseif d < -1.5 then t, tc = "WEITER WEG", C.red end
  lcd.drawText(LCD_W - 24, 112, t, DBLSIZE + RIGHT + tc)
  for i = 0, 23 do
    local h = 14 + i * 2
    lcd.drawFilledRectangle(24 + i * 18, 246 - h, 14, h, i < f * 24 and col or C.off)
  end
  lcd.drawText(24, 258, "Schneller piepen = näher dran", C.txt)
  lcd.drawText(24, 284, "SA hoch: Drohne piept mit. Funke langsam drehen, Körper schirmt ab.", SMLSIZE + C.dim)
end

local function drawGps()
  if not pos then
    local M = math.floor(LCD_W / 2)
    lcd.drawText(M, 120, "Keine Position gespeichert", MIDSIZE + CENTER + C.txt)
    lcd.drawText(M, 160, "Gibt es nur bei Drohnen mit GPS, nach dem ersten Fix", SMLSIZE + CENTER + C.dim)
    return
  end
  local key = string.format("%.6f,%.6f", pos.lat, pos.lon)
  if qrStep then
    local done = qrStep()
    if done then qr, qrStep = done, nil end
  elseif key ~= qrKey and getTime() - qrAt > 300 then
    qrStep, qrKey, qrAt = makeQR("https://maps.google.com/?q=" .. key), key, getTime()
  end
  lcd.drawFilledRectangle(12, 86, 222, 222, C.wht)
  if not qr then lcd.drawText(123, 186, "Moment ...", CENTER + C.blk) end
  for _, r in ipairs(qr or {}) do
    lcd.drawFilledRectangle(22 + r[1] * 7, 96 + r[2] * 7, r[3] * 7, 7, C.blk)
  end
  local x = 252
  lcd.drawText(x, 90, "LETZTE POSITION", SMLSIZE + C.dim)
  lcd.drawText(x, 108, string.format("%.6f", pos.lat), MIDSIZE + C.txt)
  lcd.drawText(x, 138, string.format("%.6f", pos.lon), MIDSIZE + C.txt)
  lcd.drawText(x, 180, pos.at == "live" and "LIVE" or pos.at, BOLD + (pos.at == "live" and C.grn or C.blu))
  lcd.drawText(x, 226, "Mit der Handykamera", C.txt)
  lcd.drawText(x, 248, "scannen: öffnet Maps", C.txt)
end

local function run(event, touch)
  if event == EVT_VIRTUAL_EXIT then return 1 end
  if event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV or event == EVT_VIRTUAL_ENTER then tab = 3 - tab
  elseif event == EVT_TOUCH_TAP and touch and touch.y >= 38 and touch.y < 84 then
    tab = touch.x < LCD_W / 2 and 1 or 2
  end
  local now, v = getTime(), signal()
  local g = getValue("GPS")
  if type(g) == "table" and g.lat and (g.lat ~= 0 or g.lon ~= 0) then
    pos = { lat = g.lat, lon = g.lon, at = "live" }
  elseif pos and pos.at == "live" then pos.at = "gerade eben" end
  if v then
    avg = avg and avg + (v - avg) * 0.15 or v
    slow = slow and slow + (v - slow) * 0.02 or v
    if tab == 1 and now >= nextBeep then
      local f = math.max(0, math.min(1, (avg + 110) / 80))
      playTone(500 + math.floor(f * 1700), 60, 0)
      nextBeep = now + math.floor(120 - f * 105)
    end
  else avg, slow = nil, nil end

  lcd.clear(C.bg)
  lcd.drawFilledRectangle(0, 36, LCD_W, 2, C.blu)
  lcd.drawText(12, 5, "FINDER", MIDSIZE + C.txt)
  lcd.drawText(LCD_W - 12, 10, name, BOLD + RIGHT + C.txt)
  local hw = math.floor(LCD_W / 2)
  for i, t in ipairs({ "SIGNAL", "GPS" }) do
    local x = (i - 1) * hw
    lcd.drawFilledRectangle(x + 12, 44, hw - 18, 34, tab == i and C.blu or C.panel)
    lcd.drawText(x + math.floor(hw / 2), 51, t, BOLD + CENTER + (tab == i and C.bg or C.txt))
  end
  if tab == 1 then drawSignal(v) else drawGps() end
  return 0
end

return { init = init, run = run }
