local toolName = "TNS|5 AKKUS|TNE"
-- Battery pass: tap the pack before the flight, the FullSend cockpit logs every flight for it.

-- Groups: id, name, number of packs. Never reuse or change an id, the history hangs on it.
-- MODELS lists the group ids per drone, up to four; shared groups share their history.
local ALL = { { "T", "TATTU 1400", 3 }, { "O", "OVONIC 1300", 4 }, { "P", "OVONIC 1480", 2 }, { "Q", "OVONIC 1600", 4 },
  { "L", "LAVA 550 2S", 6 }, { "M", "LAVA 680 3S", 4 }, { "G", "GNB 720 3S", 5 }, { "S", "TATTU 650 4S", 4 } }
local MODELS = { ["ERA"] = "TOPQ", ["SOURCE ONE"] = "TOPQ", ["PAVO 20"] = "LMG", ["RACER"] = "MGS" }
local GROUPS, ROWS = {}, 1

local LOG = "/LOGS/akkus.csv"
local C, file, rest = nil, nil, ""
local packs, pend, items = {}, {}, {}
local name, state, sel, focus, assign, picked = "?", nil, nil, 1, false, false

for _, g in ipairs(ALL) do
  for n = 1, g[3] do
    packs[g[1] .. n] = { id = g[1] .. n, label = g[2] .. " #" .. n, n = 0, t = 0, mah = 0, min = 0, ri = {} }
  end
end

local function book(p, r)
  p.n, p.t, p.mah, p.day = p.n + r.new, p.t + r.t, p.mah + r.mah, r.day
  if r.min > 0 and (p.min == 0 or r.min < p.min) then p.min = r.min end
  if r.ri > 0 then                            -- per drone: first three and last three values
    local q = p.ri[r.model]
    if not q then q = { n = 0, first = {}, last = {} }; p.ri[r.model] = q end
    q.n = q.n + 1
    if q.n <= 3 then q.first[q.n] = r.ri end
    q.last[#q.last + 1] = r.ri
    if #q.last > 3 then table.remove(q.last, 1) end
  end
end

-- row: date,time,model,pack,secs,startV,minV,mAh,maxA,Ri,new   correction: =,model,pack
local function add(line)
  local m, id = string.match(line, "^=,([^,]+),(%w+)")
  if m then
    if packs[id] then for _, r in ipairs(pend[m] or {}) do book(packs[id], r) end end
    pend[m] = nil
    return
  end
  local day, model, pid, t, min, mah, ri, new =
    string.match(line, "^([%d%-]+),[%d:]+,([^,]+),([%w%-]+),(%d+),[%d%.]+,([%d%.]+),(%d+),%d+,([%d%.]+),(%d)")
  if not day then return end
  local r = { day = day, model = model, t = tonumber(t), min = tonumber(min), mah = tonumber(mah),
    ri = tonumber(ri), new = tonumber(new) }
  if packs[pid] then book(packs[pid], r); pend[model] = nil
  elseif r.new == 1 or not pend[model] then pend[model] = { r }
  else pend[model][#pend[model] + 1] = r end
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
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255), grn = lcd.RGB(110, 210, 120),
    yel = lcd.RGB(255, 216, 74), red = lcd.RGB(255, 60, 50) }
  name = model.getInfo().name or "?"
  for _, g in ipairs(ALL) do
    if string.find(MODELS[name] or "", g[1], 1, true) then
      GROUPS[#GROUPS + 1] = g
      ROWS = math.max(ROWS, g[3])
    end
  end
  state = "/LOGS/akku_" .. string.gsub(name, "%W", "_") .. ".txt"
  local f = MODELS[name] and io.open(state, "r")
  if f then
    sel = string.match(io.read(f, 40) or "", "^(%w+),")
    io.close(f)
    if not packs[sel or ""] then sel = nil end
  end
  file = io.open(LOG, "r")
end

local function mean(l)
  local s = 0
  for _, v in ipairs(l) do s = s + v end
  return s / #l
end

local function health(p)
  local q
  for _, x in pairs(p.ri) do if not q or x.n > q.n then q = x end end
  if not q then return nil, "", C.dim end
  local now = mean(q.last)
  if q.n < 6 then return now, "lernt noch", C.dim end
  local k = now / mean(q.first)
  if k >= 1.4 then return now, "wird schwach", C.red end
  if k >= 1.2 then return now, "lässt nach", C.yel end
  return now, "fit", C.grn
end

local function press(it)
  if it.mode then assign = not assign return end
  local p = it.p
  if assign then
    if file then return end                   -- still reading the log
    local f = io.open(LOG, "a")
    if f then
      io.write(f, "=," .. name .. "," .. p.id .. "\n")
      io.close(f)
      add("=," .. name .. "," .. p.id)
    end
    assign = false
  elseif MODELS[name] and sel ~= p.id then
    local f = io.open(state, "w")
    if f then
      io.write(f, p.id .. "," .. p.label .. ",0\n")
      io.close(f)
      sel, picked = p.id, true
    end
  end
end

local function box(x, y, w, h, fill, it)
  items[#items + 1] = it
  it.x, it.y, it.w, it.h = x, y, w, h
  lcd.drawFilledRectangle(x, y, w, h, fill)
  if focus == #items then
    lcd.drawRectangle(x, y, w, h, C.txt)
    lcd.drawRectangle(x + 1, y + 1, w - 2, h - 2, C.txt)
  end
end

local function draw()
  local W = LCD_W
  items = {}
  lcd.clear(C.bg)
  lcd.drawFilledRectangle(0, 36, W, 2, assign and C.yel or C.blu)
  lcd.drawText(12, 5, assign and "WELCHER WAR ES?" or "AKKUS", MIDSIZE + C.txt)
  local cw = math.floor((W - 24 - 4 * (#GROUPS - 1)) / math.max(#GROUPS, 1))
  local step = math.min(57, math.floor(174 / ROWS))
  local h = step - 4
  for g, x in ipairs(GROUPS) do
    local px = 12 + (g - 1) * (cw + 4)
    lcd.drawText(px + 2, 42, x[2], SMLSIZE + C.dim)
    for n = 1, x[3] do
      local p, y = packs[x[1] .. n], 60 + (n - 1) * step
      local on = sel == p.id and not assign
      local _, _, col = health(p)
      box(px, y, cw, h, on and C.blu or C.panel, { p = p })
      local ty = y + math.floor((h - 20) / 2)
      lcd.drawText(px + 9, ty, tostring(n), BOLD + (on and C.bg or C.blu))
      lcd.drawText(px + cw - 49, ty, p.n .. "x", RIGHT + (on and C.bg or C.txt))
      lcd.drawText(px + cw - 7, ty + 2, p.min > 0 and string.format("%.2f V", p.min) or "--", SMLSIZE + RIGHT + (on and C.bg or C.dim))
      if col ~= C.dim then lcd.drawFilledCircle(px + 27, ty + 10, 5, col) end
    end
  end
  if pend[name] and not file then
    box(W - 192, 3, 180, 29, C.panel, { mode = true })
    lcd.drawText(W - 102, 8, assign and "ABBRECHEN" or "FLUG ZUORDNEN", BOLD + CENTER + C.yel)
  else
    if assign then assign = false end
    lcd.drawText(W - 12, 10, name, BOLD + RIGHT + C.txt)
  end
  if focus > #items then focus = 1 end
  -- details of the chosen pack
  lcd.drawFilledRectangle(12, 236, W - 24, 78, C.panel)
  local p = packs[sel or ""]
  if assign then
    local t, mah = 0, 0
    for _, r in ipairs(pend[name]) do t, mah = t + r.t, mah + r.mah end
    lcd.drawText(22, 242, "Letzter Flug ohne Akku", MIDSIZE + C.txt)
    lcd.drawText(22, 280, string.format("%d:%02d min, %d mAh. Tippe an, welcher Akku drin war.", math.floor(t / 60), t % 60, mah), C.dim)
  elseif not MODELS[name] then
    lcd.drawText(22, 242, "Für " .. name .. " gibt es keine Akkuliste", MIDSIZE + C.txt)
    lcd.drawText(22, 280, "Dabei sind ERA, SOURCE ONE, PAVO 20 und RACER.", C.dim)
  elseif not p then
    lcd.drawText(22, 242, "Welcher Akku ist dran?", MIDSIZE + C.txt)
    lcd.drawText(22, 280, "Antippen, dann wird der nächste Flug gezählt.", C.dim)
  else
    local ri, word, col = health(p)
    lcd.drawText(22, 240, p.label, MIDSIZE + C.txt)
    lcd.drawText(W - 22, 245, word, BOLD + RIGHT + col)
    lcd.drawText(22, 270, string.format("%d Ladungen, %d:%02d min, im Schnitt %d mAh", p.n, math.floor(p.t / 60), p.t % 60,
      p.n > 0 and math.floor(p.mah / p.n + 0.5) or 0), C.dim)
    lcd.drawText(22, 291, ri and string.format("Innenwiderstand etwa %.1f mOhm pro Zelle", ri) or "Innenwiderstand: noch keine Messung", C.dim)
    if p.day then lcd.drawText(W - 22, 291, string.sub(p.day, 9, 10) .. "." .. string.sub(p.day, 6, 7) .. ".", RIGHT + C.dim) end
  end
end

-- quick: started from the cockpit menu, returns 2 as soon as a pack is chosen
local function run(event, touch, quick)
  loadSome()
  if event == EVT_VIRTUAL_EXIT then
    if assign then assign = false else return 1 end
  elseif event == EVT_TOUCH_TAP and touch then
    for i, it in ipairs(items) do
      if touch.x >= it.x and touch.x < it.x + it.w + 3 and touch.y >= it.y and touch.y < it.y + it.h + 3 then
        focus = i
        press(it)
        break
      end
    end
  elseif #items > 0 then
    if event == EVT_VIRTUAL_NEXT then focus = focus % #items + 1
    elseif event == EVT_VIRTUAL_PREV then focus = (focus - 2) % #items + 1
    elseif event == EVT_VIRTUAL_ENTER and items[focus] then press(items[focus]) end
  end
  draw()
  if quick and picked then return 2 end
  return 0
end

return { init = init, run = run }
