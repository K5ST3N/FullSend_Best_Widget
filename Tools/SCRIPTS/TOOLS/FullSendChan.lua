local toolName = "TNS|4 KANÄLE|TNE"
-- Tap the channels in use, get the best free channel per band for the next pilot.
-- Only suggests channels inside 5725-5875 MHz (allowed range in Germany).

local FILE = "/LOGS/kanaele.txt"
local BANDS = {
  { "A", { 5865, 5845, 5825, 5805, 5785, 5765, 5745, 5725 } },
  { "B", { 5733, 5752, 5771, 5790, 5809, 5828, 5847, 5866 } },
  { "E", { 5705, 5685, 5665, 5645, 5885, 5905, 5925, 5945 } },
  { "F", { 5740, 5760, 5780, 5800, 5820, 5840, 5860, 5880 } },
  { "R", { 5658, 5695, 5732, 5769, 5806, 5843, 5880, 5917 } },
}
local ORDER = { 5, 4, 1, 2 }                 -- bands to suggest, preferred first (E has no allowed channel)
local C
local used, tips, items = {}, {}, {}         -- used: list of { b, c, f }
local best, focus = nil, 1

local function legal(f) return f >= 5725 and f <= 5875 end

local function find(b, c)
  for i, u in ipairs(used) do if u.b == b and u.c == c then return i end end
end

-- distance to the nearest channel in use
local function gap(f, skip)
  local d = 999
  for i, u in ipairs(used) do
    if i ~= skip then d = math.min(d, math.abs(f - u.f)) end
  end
  return d
end

-- two transmitters also disturb at 2*a-b: how close would such a product come to a
-- pilot if somebody took channel f? (only products that involve f)
local function mix(f)
  local d = 999
  for i, u in ipairs(used) do
    for j, v in ipairs(used) do
      if i ~= j then
        d = math.min(d, math.abs(2 * f - u.f - v.f), math.abs(2 * u.f - f - v.f))
      end
    end
  end
  return d
end

local function rate(d)
  if d >= 60 then return "super", C.grn end
  if d >= 37 then return "gut", C.grn end
  if d >= 25 then return "knapp", C.yel end
  return "zu nah", C.red
end

-- The search runs in small steps, one part per screen refresh: the cockpit widget
-- may only use a limited number of instructions at a time.
local cells, minGap, job = {}, 999, nil

local function suggest()
  tips, best, job, cells, minGap = {}, nil, nil, {}, 999
  for b = 1, #BANDS do cells[b] = {} end
  for i, u in ipairs(used) do
    cells[u.b][u.c] = "on"
    minGap = math.min(minGap, gap(u.f, i))
  end
  if #used > 0 then job = { band = 1, n = 1, c = 1, top = -1, tips = {} } end
end

local function work()
  if not job then return end
  if job.band <= #BANDS then                 -- first shade the channels that are too close
    local b = job.band
    for c, f in ipairs(BANDS[b][2]) do
      if not cells[b][c] then cells[b][c] = gap(f) < 37 end
    end
    job.band = b + 1
    return
  end
  for _ = 1, #used > 5 and 2 or 4 do
    local b = ORDER[job.n]
    local f = BANDS[b][2][job.c]
    if legal(f) then
      local d, t = gap(f), job.t
      -- beyond 80 MHz more distance hardly helps; then the preferred band wins
      local s = math.min(d, 80) * 10 + math.min(mix(f), 15) * 5 + math.min(d, 200) / 100
      if not t or s > t.s then job.t = { b = b, c = job.c, f = f, d = d, s = s } end
    end
    job.c = job.c + 1
    if job.c > 8 then
      job.tips[job.n] = job.t
      if job.t.s > job.top + 5 then job.top, job.best = job.t.s, job.n end
      job.n, job.c, job.t = job.n + 1, 1, nil
      if job.n > #ORDER then
        tips, best, job = job.tips, job.best, nil
        return
      end
    end
  end
end

local function save()
  local f = io.open(FILE, "w")
  if not f then return end
  for _, u in ipairs(used) do io.write(f, u.b .. u.c .. ";") end
  io.close(f)
end

local function toggle(b, c)
  local i = find(b, c)
  if i then table.remove(used, i)
  elseif #used < 8 then used[#used + 1] = { b = b, c = c, f = BANDS[b][2][c] } end
  suggest()
  save()
end

local function init()
  C = { bg = lcd.RGB(11, 13, 17), panel = lcd.RGB(24, 29, 36), txt = lcd.RGB(240, 243, 248),
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255), off = lcd.RGB(88, 97, 110),
    yel = lcd.RGB(255, 216, 74), red = lcd.RGB(255, 60, 50), grn = lcd.RGB(110, 210, 120) }
  local f = io.open(FILE, "r")
  if f then
    local s = io.read(f, 60) or ""
    io.close(f)
    for i = 1, #s - 1 do
      local b, c = tonumber(string.sub(s, i, i)), tonumber(string.sub(s, i + 1, i + 1))
      if b and c and BANDS[b] and BANDS[b][2][c] and not find(b, c) and #used < 8 then
        used[#used + 1] = { b = b, c = c, f = BANDS[b][2][c] }
      end
    end
  end
  suggest()
end

local function box(x, y, w, h, fill, item)
  items[#items + 1] = item
  item.x, item.y, item.w, item.h = x, y, w, h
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
  lcd.drawFilledRectangle(0, 36, W, 2, C.blu)
  lcd.drawText(12, 5, "KANÄLE", MIDSIZE + C.txt)
  for c = 1, 8 do lcd.drawText(34 + (c - 1) * 55 + 26, 40, tostring(c), SMLSIZE + CENTER + C.dim) end
  for b, band in ipairs(BANDS) do
    local y = 56 + (b - 1) * 32
    lcd.drawText(12, y + 5, band[1], BOLD + C.txt)
    for c, f in ipairs(band[2]) do
      local on = cells[b][c] == "on"
      box(34 + (c - 1) * 55, y, 52, 29, on and C.blu or C.panel, { b = b, c = c })
      local col = on and C.bg or (not legal(f) and C.yel or (cells[b][c] and C.off or C.txt))
      lcd.drawText(34 + (c - 1) * 55 + 26, y + 5, tostring(f), CENTER + (on and BOLD or 0) + col)
    end
  end
  if #used == 0 then
    lcd.drawText(math.floor(W / 2), 230, "Tippe an, wer schon wo fliegt", MIDSIZE + CENTER + C.txt)
    lcd.drawText(math.floor(W / 2), 264, "Dann kommt hier der beste Kanal für den Nächsten", SMLSIZE + CENTER + C.dim)
  else
    for n, t in ipairs(tips) do
      local x = 12 + (n - 1) * 115
      local word, col = rate(t.d)
      box(x, 220, 111, 66, C.panel, { b = t.b, c = t.c })
      if n == best then lcd.drawFilledRectangle(x, 220, 111, 3, C.blu) end
      lcd.drawText(x + 9, 225, BANDS[t.b][1] .. t.c, MIDSIZE + (n == best and C.blu or C.txt))
      lcd.drawText(x + 103, 231, tostring(t.f), RIGHT + C.dim)
      lcd.drawText(x + 9, 262, word, BOLD + col)
      lcd.drawText(x + 103, 265, t.d .. " MHz", SMLSIZE + RIGHT + C.dim)
    end
  end
  box(W - 112, 4, 100, 28, C.panel, { clear = true })
  lcd.drawText(W - 62, 8, "LEEREN", CENTER + C.txt)
  if #used > 1 then
    local d = minGap
    local word, col = rate(d)
    lcd.drawText(12, 296, string.format("%d Piloten, kleinster Abstand %d MHz: %s", #used, d, word), SMLSIZE + col)
  elseif #used == 1 then
    lcd.drawText(12, 296, "Vorschlag antippen = belegt, dann kommt der nächste", SMLSIZE + C.dim)
  end
  lcd.drawText(W - 12, 296, "Gelb: nicht erlaubt", SMLSIZE + RIGHT + C.yel)
end

local function press(it)
  if it.clear then used = {}; suggest(); save() else toggle(it.b, it.c) end
end

local function run(event, touch)
  work()
  if event == EVT_VIRTUAL_EXIT then return 1 end
  if event == EVT_TOUCH_TAP and touch then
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
  if focus > #items then focus = #items end
  return 0
end

return { init = init, run = run }
