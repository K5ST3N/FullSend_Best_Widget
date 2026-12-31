local toolName = "TNS|3 FLUGBUCH|TNE"
-- Flight log per drone, written by the FullSend cockpit widget.

local LOG = "/LOGS/fullsend.csv"
local KEEP = 7
local C, file, rest = nil, nil, ""
local list, byName, items = {}, {}, {}
local total = { n = 0, t = 0 }
local focus, open = 1, nil

local function add(line)
  local day, clock, name, t, min, mah, amp, cont =
    string.match(line, "^([%d%-]+),([%d:]+),([^,]+),(%d+),([%d%.]+),(%d+),(%d+)(,?c?)")
  if not day then return end
  t, min, mah, amp = tonumber(t), tonumber(min), tonumber(mah), tonumber(amp)
  local m = byName[name]
  if not m then
    m = { name = name, n = 0, t = 0, min = 0, mah = 0, last = {} }
    byName[name] = m
    list[#list + 1] = m
  end
  m.t, m.mah, total.t = m.t + t, m.mah + mah, total.t + t
  if min > 0 and (m.min == 0 or min < m.min) then m.min = min end
  local p = m.last[1]
  if cont == ",c" and p then                 -- short stop on the same pack: still the same flight
    p.t, p.mah, p.amp = p.t + t, p.mah + mah, math.max(p.amp, amp)
    if min > 0 and (p.min == 0 or min < p.min) then p.min = min end
    return
  end
  m.n, total.n = m.n + 1, total.n + 1
  table.insert(m.last, 1, { day = day, clock = clock, t = t, min = min, mah = mah, amp = amp })
  if #m.last > KEEP then table.remove(m.last) end
end

local function loadSome()
  if not file then return end
  for _ = 1, 4 do
    local s = io.read(file, 512)
    if not s or #s == 0 then
      io.close(file)
      file = nil
      if rest ~= "" then add(rest) end
      return
    end
    rest = rest .. s
    while true do
      local p = string.find(rest, "\n", 1, true)
      if not p then break end
      add(string.sub(rest, 1, p - 1))
      rest = string.sub(rest, p + 1)
    end
  end
end

local function init()
  C = { bg = lcd.RGB(11, 13, 17), panel = lcd.RGB(24, 29, 36), txt = lcd.RGB(240, 243, 248),
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255),
    yel = lcd.RGB(255, 216, 74), red = lcd.RGB(255, 60, 50) }
  file = io.open(LOG, "r")
end

local function dur(s)
  if s >= 3600 then return string.format("%d:%02d h", math.floor(s / 3600), math.floor(s % 3600 / 60)) end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function volt(m, name)
  if m == 0 then return "--", C.dim end
  local air = string.sub(name, 1, 5) == "AIR65"
  local low, crit = air and 3.4 or 3.5, air and 3.2 or 3.3
  return string.format("%.2f V", m), m < crit and C.red or (m < low and C.yel or C.txt)
end

local function head(t, right)
  lcd.drawFilledRectangle(0, 36, LCD_W, 2, C.blu)
  lcd.drawText(12, 5, t, MIDSIZE + C.txt)
  lcd.drawText(LCD_W - 12, 10, right, BOLD + RIGHT + C.txt)
end

local function overview()
  head("FLUGBUCH", string.format("%d Flüge  %s", total.n, dur(total.t)))
  items = {}
  if #list == 0 then
    local M = math.floor(LCD_W / 2)
    lcd.drawText(M, 130, "Noch keine Flüge", MIDSIZE + CENTER + C.txt)
    lcd.drawText(M, 168, "Ab 10 Sekunden Flugzeit wird automatisch eingetragen", SMLSIZE + CENTER + C.dim)
    return
  end
  for _, h in ipairs({ { 24, "DROHNE", 0 }, { 218, "FLÜGE", RIGHT }, { 300, "ZEIT", RIGHT },
    { 382, "MIN / ZELLE", RIGHT }, { 456, "MAH / FLUG", RIGHT } }) do
    lcd.drawText(h[1], 44, h[2], SMLSIZE + h[3] + C.dim)
  end
  for i = 1, math.min(#list, 6) do
    local m, y = list[i], 62 + (i - 1) * 42
    items[i] = { y = y, m = m }
    lcd.drawFilledRectangle(12, y, LCD_W - 24, 37, C.panel)
    if i == focus then lcd.drawFilledRectangle(12, y, 4, 37, C.blu) end
    if i == focus then lcd.drawRectangle(12, y, LCD_W - 24, 37, C.blu) end
    local v, vc = volt(m.min, m.name)
    lcd.drawText(24, y + 9, m.name, BOLD + C.txt)
    lcd.drawText(218, y + 9, tostring(m.n), RIGHT + C.txt)
    lcd.drawText(300, y + 9, dur(m.t), RIGHT + C.txt)
    lcd.drawText(382, y + 9, v, RIGHT + vc)
    lcd.drawText(456, y + 9, m.mah > 0 and tostring(math.floor(m.mah / m.n + 0.5)) or "--", RIGHT + C.txt)
  end
end

local function detail(m)
  head(m.name, string.format("%d Flüge  %s", m.n, dur(m.t)))
  for _, h in ipairs({ { 24, "DATUM", 0 }, { 230, "ZEIT", RIGHT }, { 310, "MIN / ZELLE", RIGHT },
    { 384, "MAH", RIGHT }, { 456, "MAX A", RIGHT } }) do
    lcd.drawText(h[1], 44, h[2], SMLSIZE + h[3] + C.dim)
  end
  for i, f in ipairs(m.last) do
    local y = 62 + (i - 1) * 33
    lcd.drawFilledRectangle(12, y, LCD_W - 24, 29, C.panel)
    local v, vc = volt(f.min, m.name)
    lcd.drawText(24, y + 5, string.sub(f.day, 9, 10) .. "." .. string.sub(f.day, 6, 7) .. ".  " .. f.clock, C.txt)
    lcd.drawText(230, y + 5, dur(f.t), RIGHT + BOLD + C.txt)
    lcd.drawText(310, y + 5, v, RIGHT + vc)
    lcd.drawText(384, y + 5, f.mah > 0 and tostring(f.mah) or "--", RIGHT + C.txt)
    lcd.drawText(456, y + 5, f.amp > 0 and tostring(f.amp) or "--", RIGHT + C.txt)
  end
  lcd.drawText(24, 298, "Antippen oder RTN: zurück", SMLSIZE + C.dim)
end

local function run(event, touch)
  loadSome()
  if event == EVT_VIRTUAL_EXIT then
    if open then open = nil else return 1 end
  elseif open then
    if event == EVT_TOUCH_TAP or event == EVT_VIRTUAL_ENTER then open = nil end
  elseif event == EVT_TOUCH_TAP and touch then
    for i, it in ipairs(items) do
      if touch.y >= it.y and touch.y < it.y + 37 then focus = i; open = it.m end
    end
  elseif #items > 0 then
    if event == EVT_VIRTUAL_NEXT then focus = focus % #items + 1
    elseif event == EVT_VIRTUAL_PREV then focus = (focus - 2) % #items + 1
    elseif event == EVT_VIRTUAL_ENTER then open = items[focus].m end
  end
  lcd.clear(C.bg)
  if open then detail(open) else overview() end
  return 0
end

return { init = init, run = run }
