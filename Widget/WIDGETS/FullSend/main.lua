-- FULL SEND cockpit widget (EdgeTX 2.11+, 480x320)
-- Armed state comes from Betaflight telemetry (sensor FM), not from a switch.

-- Zellen: 0 = automatic. Ansicht: 0 = GPS, 1 = Standard, 2 = Mini (little telemetry)
local options = { { "Zellen", VALUE, 0, 0, 6 }, { "Ansicht", VALUE, 0, 0, 2 } }

local NAMES = { ACRO = "ACRO", AIR = "ACRO", ANGL = "ANGLE", STAB = "ANGLE",
  HOR = "HORIZON", ALTH = "ALT HOLD", POSH = "POS HOLD", RTH = "RESCUE",
  PASS = "PASSTHRU", MANU = "PASSTHRU", CHIR = "CHIRP", ["!FS!"] = "FAILSAFE" }

local function num(name)
  local v = getValue(name)
  if type(v) == "number" then return v end
  return 0
end

local function guessCells(v)
  if v < 3 then return 0 end
  if v <= 4.45 then return 1 end
  if v <= 8.9 then return 2 end
  if v <= 13.2 then return 3 end
  if v <= 17.8 then return 4 end
  return 6
end

-- Switch positions that block arming. sb: alt/pos hold in the upper position,
-- sd: failsafe below, "rescue": GPS rescue above, pre: needs prearm (SH).
local SETUP = {
  ["ERA"] = { sb = true, sd = "rescue", pre = true, pack = true },
  ["PAVO 20"] = { sb = true, sd = true, pre = true, pack = true },
  ["SOURCE ONE"] = { sb = true, sd = true, pre = true, pack = true },
  ["RACER"] = { sd = true, pre = true, pack = true },
  ["AIR65 FREE"] = {},
  ["AIR65 CHAMP"] = { sb = true, sd = true, pre = true },
}

local LOG = "/LOGS/fullsend.csv"

-- low / critical volts per cell
local function limits(w)
  if w.cells == 1 then return 3.4, 3.2 end
  return 3.5, 3.3
end

local function stamp(sep)
  local d = getDateTime()
  return string.format("%04d-%02d-%02d%s%02d:%02d", d.year, d.mon, d.day, sep, d.hour, d.min)
end

local function savePos(w)
  if not w.lat then return end
  local f = io.open("/LOGS/gps_" .. string.gsub(w.name, "%W", "_") .. ".txt", "w")
  if f then
    io.write(f, string.format("%.6f,%.6f,%s\n", w.lat, w.lon, stamp(" ")))
    io.close(f)
  end
  w.posAt = getTime()
end

-- battery pass (tool "5 AKKUS"): the chosen pack is stored as "id,label,flown"
local function packFile(w) return "/LOGS/akku_" .. string.gsub(w.name, "%W", "_") .. ".txt" end

local function readPack(w)
  w.packAt, w.pack = getTime(), nil
  local f = io.open(packFile(w), "r")
  if not f then return end
  local id, label, flown = string.match(io.read(f, 40) or "", "^(%w+),([^,]+),(%d)")
  io.close(f)
  if id then w.pack = { id = id, label = label, flown = flown == "1" } end
end

local function writePack(w)
  local f, p = io.open(packFile(w), "w"), w.pack
  if not f then return end
  io.write(f, p and string.format("%s,%s,%d\n", p.id, p.label, p.flown and 1 or 0) or "-\n")
  io.close(f)
end

local function logPack(w, f)
  readPack(w)
  local h = io.open("/LOGS/akkus.csv", "a")
  if not h then return end
  local ri = f.sii >= 2000 and w.cells > 0 and math.max(0, f.siv / f.sii * 1000 / w.cells) or 0
  io.write(h, string.format("%s,%s,%s,%d,%.2f,%.2f,%d,%d,%.2f,%d\n", stamp(","), w.name, w.pack and w.pack.id or "-",
    math.floor(f.t / 100), f.start, f.min < 99 and f.min or 0, math.max(0, math.floor(f.cap - f.cap0)),
    math.floor(f.amp + 0.5), ri, w.first and 1 or 0))
  io.close(h)
  w.first = false
  if w.pack and not w.pack.flown then
    w.pack.flown = true
    writePack(w)
  end
end

local function finish(w)
  local f = w.flight
  w.flight = nil
  if not f then return end
  savePos(w)
  -- under 10 s is no flight, unless it continues one (turtle mode, short signal gap)
  if f.t < 1000 and not f.cont then return end
  w.lastEnd = getTime()
  -- landing callout: turtle mode and quick restarts count as one flight
  w.sumT = (f.cont and w.sumT or 0) + f.t
  w.sumMin = math.min(f.cont and w.sumMin or 99, f.min)
  w.sayAt = not f.crash and w.lastEnd + 150 or nil
  local h = io.open(LOG, "a")
  if h then
    io.write(h, string.format("%s,%s,%d,%.2f,%d,%d%s\n", stamp(","), w.name, math.floor(f.t / 100),
      f.min < 99 and f.min or 0, math.max(0, math.floor(f.cap - f.cap0)), math.floor(f.amp + 0.5), f.cont and ",c" or ""))
    io.close(h)
  end
  if w.packs then logPack(w, f) end
end

-- "two minutes and fifty seconds, three point five five volts" (lowest cell voltage)
local function landed(w)
  if not w.sayAt or getTime() < w.sayAt then return end
  w.sayAt = nil
  playDuration(math.floor(w.sumT / 100), 0)
  if w.sumMin >= 99 then return end
  local v = math.floor(w.sumMin * 100 + 0.5)
  if math.floor(v / 10) % 10 == 0 then playNumber(math.floor(v / 10), UNIT_VOLTS, PREC1)
  else                                       -- the radio itself only speaks one decimal
    playNumber(math.floor(v / 10), 0, PREC1)
    playNumber(v % 10, UNIT_VOLTS)
  end
end

-- written right after landing, so switching the radio off quickly loses nothing;
-- a restart within 20 s is marked as part of the same flight
local function flight(w, run, dt)
  local f = w.flight
  if run then
    w.sayAt = nil
    if not f then
      f = { t = 0, min = 99, start = w.cell, sii = 0, siv = 0, cap0 = num("Capa"), cap = 0, amp = 0,
        cont = w.lastEnd ~= nil and getTime() - w.lastEnd < 2000 }
      w.flight = f
    end
    f.idle = 0
    f.t = f.t + dt
    if w.cell > 0 and w.cell < f.min then f.min = w.cell end
    f.cap = math.max(f.cap, num("Capa"))
    f.amp = math.max(f.amp, num("Curr"))
    -- internal resistance: how much the voltage drops when the current jumps
    if w.packs then
      local v, i = num("RxBt"), num("Curr")
      if v > 3 and (v ~= f.pv or i ~= f.pi) then
        if f.pv then
          local di = i - f.pi
          f.sii, f.siv = f.sii + di * di, f.siv - di * (v - f.pv)
        end
        f.pv, f.pi = v, i
      end
    end
    if getTime() - w.posAt > 1000 then savePos(w) end
  elseif f then
    if f.idle == 0 and not w.link then
      savePos(w)
      f.crash = num("sf") > 500               -- signal lost while armed: no callout
    end
    f.idle = f.idle + math.max(dt, 1)
    if f.idle >= (w.link and 100 or 200) then finish(w) end
  end
  landed(w)
end

local function battery(w, run, dt, now)
  if not run or w.cell == 0 then w.lowT, w.critT = 0, 0 return end
  local low, crit = limits(w)
  w.lowT = w.cell < low + 0.01 and w.lowT + dt or 0
  w.critT = w.cell < crit + 0.01 and w.critT + dt or 0
  if w.critT >= 150 then
    if now - w.critAt >= 1000 then
      playFile("clobat.wav")
      playHaptic(40, 15, 0)
      playHaptic(40, 15, 0)
      w.critAt, w.lowSaid = now, true
    end
  elseif w.lowT >= 200 and not w.lowSaid then
    playFile("lowbat.wav")
    playHaptic(25, 0, 0)
    w.lowSaid = true
  end
end

-- preflight check: list of { title, text, state } with state 2 ok, 1 so-so, 0 bad
local function check(w)
  local c, set = {}, SETUP[w.name] or {}
  if w.cell > 0 then
    c[1] = { "AKKU", string.format("%.2f V", w.cell), w.cell >= 3.99 and 2 or (w.cell >= 3.79 and 1 or 0) }
  else c[1] = { "AKKU", "keine Daten", 1 } end
  local lq = num("RQly")
  c[2] = { "LINK", lq .. " %", lq >= 90 and 2 or (lq >= 70 and 1 or 0) }
  if (w.options.Ansicht or 0) == 0 then
    local n = num("Sats")
    c[3] = { "GPS", n .. " Sats", n >= 8 and 2 or 0 }
  end
  local sb, sd = num("sb"), num("sd")
  local bad
  if num("sf") > 500 then bad = "SF hoch"
  elseif sb > 500 or (set.sb and sb < -500) then bad = set.sb and "SB Mitte" or "SB hoch"
  elseif set.sd and (sd > 500 or (set.sd == "rescue" and sd < -500)) then
    bad = set.sd == "rescue" and "SD Mitte" or "SD hoch"
  elseif num("thr") > -900 then bad = "Gas runter" end
  c[#c + 1] = { "SCHALTER", bad or "passt", bad and 0 or 2 }
  local worst = 2
  for _, x in ipairs(c) do if x[3] < worst then worst = x[3] end end
  w.hard = bad ~= nil or (c[3][1] == "GPS" and c[3][3] == 0)   -- these really block arming
  w.pre = set.pre
  w.check, w.ready = c, worst == 2
end

-- everything on the cockpit back to zero (new pack, detected or by the menu tile)
local function newPack(w)
  finish(w)
  w.lastEnd = nil
  w.first = true
  w.time, w.min = 0, 99
  w.lowT, w.critT = 0, 0
  w.lowSaid, w.saidReady = false, false
  w.cap0 = 0
end

-- used capacity since the last reset; the drone itself restarts at 0 after power-up
local function used(w)
  local c = num("Capa")
  if c < w.cap0 then w.cap0 = 0 end
  return c - w.cap0
end

-- The first voltage after plugging in can be too low, then the cell count is too small.
-- More than 4.45 V per cell for a second is impossible: count again, also for the running flight.
local function recount(w, v, dt)
  local g = guessCells(v)
  if w.cells == 0 or g <= w.cells or v <= w.cells * 4.45 then w.overT = 0 return end
  w.overT = (w.overT or 0) + math.max(0, math.min(dt, 50))
  if w.overT < 100 then return end
  local k, f = w.cells / g, w.flight
  w.cells, w.overT = g, 0
  w.min = f and w.min * k or 99
  if f then
    f.start = f.start * k
    if f.min < 99 then f.min = f.min * k end
  end
end

local function tick(w)
  local now = getTime()
  local dt = now - w.last
  w.last = now
  if w.packs and not w.armed and now - w.packAt >= 300 then readPack(w) end
  w.link = (getRSSI() or 0) > 0
  if not w.link then
    w.armed = false
    w.fresh, w.linkAt = true, nil
    if w.lost == 0 then w.lost = now end
    w.check, w.ready, w.readyT = nil, false, 0
    flight(w, false, dt)
    return
  end
  -- without battery data: a break of more than 5 s counts as a new flight
  if w.lost > 0 then
    if w.volt == 0 and now - w.lost > 500 then w.time = 0 end
    w.lost = 0
  end
  local v = num("RxBt")
  -- After a reconnect EdgeTX still shows the last values of the old pack until the drone
  -- sends its first battery message (2-5 s): ignore them, then compare for a moment.
  if w.fresh and not w.linkAt then
    w.linkAt, w.refV, w.refCap, w.stale = now, w.volt, w.lastCap, w.lastV
  end
  local cap = num("Capa")
  if w.stale and (v ~= w.stale or cap ~= w.lastCap or now - w.linkAt > 800) then w.stale = nil end
  if v > 3 and not w.stale then
    if w.fresh then
      -- new pack: clearly higher voltage than before, or too low for the old cell count
      -- or a full pack with another cell count (3S after 4S), checked only while disarmed.
      -- The mAh counter tells whether the drone was really powered off in between.
      local g, n = guessCells(v), math.max(w.cells, 1)
      local off, on = cap < w.refCap, w.refCap >= 10 and cap >= w.refCap
      if w.refV == 0 or (not on and v > w.refV + 0.2 * n) or (off and v > w.refV + 0.1 * n)
        or (g > 0 and g ~= w.cells and v / g >= 4.0 and num("sf") < 500)
        or (w.cells > 0 and v / w.cells < 3.0) then
        w.cells = g
        newPack(w)
        if w.packs then                       -- the old choice was already flown: ask again
          readPack(w)
          if w.pack and w.pack.flown then
            w.pack = nil
            writePack(w)
          end
        end
        w.fresh = false
      elseif now - w.linkAt > 1000 then w.fresh = false end
    end
    w.volt, w.lastV, w.lastCap = v, v, cap
    if (w.options.Zellen or 0) == 0 then recount(w, v, dt) end
  end
  if w.options.Zellen and w.options.Zellen > 0 then w.cells = w.options.Zellen end
  if w.cells > 0 and w.volt > 0 then
    w.cell = w.volt / w.cells
    if w.cell < w.min then w.min = w.cell end
  end
  local fm = getValue("FM")
  if type(fm) ~= "string" or fm == "" then
    w.armed = false
    w.mode = "--"
    w.block = false
  else
    local tail = string.sub(fm, -1)
    if fm == "!FS!" then
      w.mode, w.block = "FAILSAFE", false      -- keep last armed state
    else
      local off = tail == "*" or tail == "!" or tail == "?"
      local base = off and string.sub(fm, 1, -2) or fm
      w.armed = not off and base ~= "OK" and base ~= "WAIT" and base ~= "!ERR"
      w.block = tail == "!"
      w.mode = NAMES[base] or base
    end
  end
  -- no flight mode telemetry: arm switch on and throttle raised once (no armed claim)
  local run = w.armed or (w.mode == "--" and num("sf") > 500 and (num("thr") > -900 or w.flight ~= nil))
  if dt < 0 or dt >= 500 then dt = 0 end
  if run then w.time = w.time + dt end
  local g = getValue("GPS")
  if type(g) == "table" and g.lat and (g.lat ~= 0 or g.lon ~= 0) then w.lat, w.lon = g.lat, g.lon end
  flight(w, run, dt)
  battery(w, run, dt, now)
  if w.armed or w.mode == "FAILSAFE" then w.check, w.ready, w.readyT = nil, false, 0
  else
    check(w)
    w.readyT = w.ready and w.readyT + dt or 0
    if w.readyT >= 200 and w.time == 0 and not w.saidReady then
      playFile("ready.wav")
      w.saidReady = true
    end
  end
end

local function create(zone, opts)
  return { zone = zone, options = opts, last = getTime(), link = false,
    armed = false, block = false, fresh = true, mode = "--",
    volt = 0, cell = 0, cells = 0, min = 99, time = 0, lost = 0,
    cap0 = 0, lastCap = 0,
    name = model.getInfo().name or "?", lowT = 0, critT = 0, critAt = -1000, lowSaid = false,
    posAt = -1000, readyT = 0, saidReady = false, ready = false,
    packs = (SETUP[model.getInfo().name or "?"] or {}).pack, packAt = -1000, first = true }
end

local function update(w, opts) w.options = opts end

-- battery state for the gimbal light (/SCRIPTS/RGBLED/send.lua): percent + 1, warning * 1000
local function publish(w)
  if not setShmVar then return end
  local v = 0
  if w.link and w.cell > 0 then
    v = 1 + math.floor(100 * math.max(0, math.min(1, (w.cell - 3.3) / 0.9)))
    if w.armed then v = v + (w.critT >= 150 and 2000 or (w.lowSaid and 1000 or 0)) end
  end
  if v ~= w.shm then setShmVar(11, v); w.shm = v end
end

-- a tool that was left in the middle of something may finish it
local function tidy(w)
  if w.tidy and w.tidy() then w.tidy = nil end
end

local function background(w) tick(w); publish(w); tidy(w) end

local function bar(x, y, w, h, n, frac, col, off)
  local sw = math.floor((w - (n - 1) * 3) / n)
  local lit = math.floor(frac * n + 0.5)
  for i = 0, n - 1 do
    lcd.drawFilledRectangle(x + i * (sw + 3), y, sw, h, i < lit and col or off)
  end
end

-- terminal style start screen, once after power-on (about 4 s, real values)
local booted, bootAt = false, nil

local function drawBoot(w, W, H, BG, TXT, DIM, BLU, GRN, YEL)
  if w.armed then return false end            -- never cover the cockpit in flight
  local now = getTime()
  bootAt = bootAt or now
  local t = now - bootAt
  if t > 400 then return false end
  if not w.boot then
    local log = io.open(LOG, "r")
    if log then io.close(log) end
    w.boot = {
      { "loading firmware", "EdgeTX " .. tostring((getVersion())), true },
      { "loading model", w.name, true },
      { "checking radio battery", string.format("%.1f V", num("tx-voltage")), true },
      { "checking arm switch", num("sf") > 500 and "ON!" or "safe", num("sf") <= 500 },
      { "opening flight log", log and "ok" or "empty", true },
      { "searching drone", nil, true },
    }
  end
  w.boot[6][2] = w.link and "connected" or "waiting"
  w.boot[6][3] = w.link
  local o = H >= 300 and 6 or 0
  lcd.drawFilledRectangle(0, 0, W, H, BG)
  local x = o > 0 and 58 or 16                 -- keep clear of the menu button
  lcd.drawText(x, 12 + o, "pilot@gx15:~$", BOLD + GRN)
  lcd.drawText(x + 120, 12 + o, "./fullsend", TXT)
  for i, l in ipairs(w.boot) do
    if t >= i * 32 then
      local y = 18 + o + i * 25
      lcd.drawText(16, y, "[ " .. (l[3] and "OK" or "..") .. " ]", BOLD + (l[3] and GRN or YEL))
      lcd.drawText(72, y, l[1], DIM)
      lcd.drawText(W - 16, y, l[2], RIGHT + (l[3] and TXT or YEL))
    end
  end
  if t >= 230 then
    lcd.drawText(16, 206 + o * 4, "Welcome, pilot.", DBLSIZE + TXT)
  end
  if math.floor(now / 25) % 2 == 0 then       -- blinking cursor
    if t >= 230 then lcd.drawFilledRectangle(270, 212 + o * 4, 14, 26, BLU)
    else lcd.drawFilledRectangle(16, 46 + o + math.floor(t / 32) * 25, 9, 16, BLU) end
  end
  return true
end

-- Touch menu: a long press on the cockpit makes EdgeTX switch the widget to full screen,
-- only then it receives touches. The tools are the same files as in the SYS menu.
local MENU = {
  { "AKKUS", "FullSendPack" }, { "VTX", "FullSendVTX", "Kanal und Leistung" },
  { "BETAFLIGHT", "FullSendBF", "PID, Rates, OSD" }, { "KANÄLE", "FullSendChan", "Freier Kanal" }, { "FLUGBUCH", "FullSendLog", "Alle Flüge" },
  { "FINDER", "FullSendFinder", "Drohne suchen" },
  { "LICHT", "FullSendLight", "Gimbal-LEDs" }, { "COCKPIT", nil, "Zurück" },
}

local function leave(w)
  if w.tool then w.tidy = w.tool.tidy end
  w.tool, w.closing, w.packAt = nil, true, -1000
  lcd.exitFullScreen()
end

local function start(w, item)
  if not item[2] then return leave(w) end
  if item[2] == "FullSendPack" and not w.packs then   -- no pack list: only reset the cockpit
    newPack(w)
    w.cap0 = num("Capa")
    if not w.link then w.volt, w.cell, w.cells = 0, 0, 0 end
    playTone(1400, 120, 30)
    return leave(w)
  end
  local chunk = loadScript("/SCRIPTS/TOOLS/" .. item[2] .. ".lua")
  if not chunk then w.menuMsg = item[1] .. " fehlt auf der SD-Karte" return end
  local t = chunk()
  if t.init then t.init() end
  w.tool, w.menuMsg = t, nil
end

-- returns true while the menu or a tool covers the cockpit
local function menu(w, event, touch)
  if w.closing then return false end
  if w.armed then leave(w) return false end   -- in flight only the cockpit
  local now = getTime()
  if not w.menuAt then w.menuAt, w.focus, w.menuMsg = now, 1, nil end
  if now - w.menuAt < 30 then event, touch = 0, nil end   -- the finger that opened the menu
  if w.tool then
    local r = w.tool.run(event, touch, true)
    if r == 0 then return true end
    w.tool = nil
    if r == 2 then leave(w) else w.packAt = -1000 end
    return true
  end
  local go
  if event == EVT_VIRTUAL_EXIT then leave(w) return true
  elseif event == EVT_VIRTUAL_NEXT then w.focus = w.focus % #MENU + 1
  elseif event == EVT_VIRTUAL_PREV then w.focus = (w.focus - 2) % #MENU + 1
  elseif event == EVT_VIRTUAL_ENTER then go = w.focus end
  local TXT, DIM, BLU = lcd.RGB(240, 243, 248), lcd.RGB(140, 150, 164), lcd.RGB(64, 160, 255)
  lcd.drawFilledRectangle(0, 0, LCD_W, LCD_H, lcd.RGB(11, 13, 17))
  lcd.drawFilledRectangle(0, 36, LCD_W, 2, BLU)
  lcd.drawText(12, 5, "FULL SEND", MIDSIZE + TXT)
  lcd.drawText(LCD_W - 12, 10, w.name, BOLD + RIGHT + TXT)
  for i, m in ipairs(MENU) do
    local x, y = 12 + ((i - 1) % 3) * 154, 46 + math.floor((i - 1) / 3) * 82
    local tw = i == #MENU and 468 - x or 148
    if event == EVT_TOUCH_TAP and touch and touch.x >= x and touch.x < x + tw and touch.y >= y and touch.y < y + 76 then
      w.focus, go = i, i
    end
    local sub, col = m[3], DIM
    if i == 1 then
      if not w.packs then sub = "Alles auf null"
      elseif w.pack then sub, col = w.pack.label, BLU
      else sub, col = "Akku wählen", lcd.RGB(255, 216, 74) end
    end
    lcd.drawFilledRectangle(x, y, tw, 76, lcd.RGB(24, 29, 36))
    if w.focus == i then lcd.drawFilledRectangle(x, y, tw, 4, BLU) end
    lcd.drawText(x + math.floor(tw / 2), y + 16, i == 1 and not w.packs and "NEUER AKKU" or m[1],
      MIDSIZE + CENTER + TXT)
    lcd.drawText(x + math.floor(tw / 2), y + 49, sub, SMLSIZE + CENTER + col)
  end
  lcd.drawText(12, 298, w.menuMsg or "Kachel antippen. RTN: zurück", SMLSIZE + DIM)
  if go then start(w, MENU[go]) end
  return true
end

local function refresh(w, event, touch)
  tick(w)
  publish(w)
  tidy(w)
  if event == nil then
    if w.tool then w.tidy = w.tool.tidy end
    if w.menuAt or w.tool then w.menuAt, w.tool, w.packAt = nil, nil, -1000 end
    w.closing = false
  else
    booted = true
    if menu(w, event, touch) then return end
  end
  local W, H = w.zone.w, w.zone.h
  if event ~= nil then W, H = LCD_W, LCD_H end
  local BG, PANEL = lcd.RGB(11, 13, 17), lcd.RGB(24, 29, 36)
  local TXT, DIM = lcd.RGB(240, 243, 248), lcd.RGB(140, 150, 164)
  local INK = lcd.RGB(11, 13, 17)
  local BLU, YEL = lcd.RGB(64, 160, 255), lcd.RGB(255, 216, 74)
  local RED, GRN = lcd.RGB(255, 60, 50), lcd.RGB(110, 210, 120)
  if not booted then
    if drawBoot(w, W, H, BG, TXT, DIM, BLU, GRN, YEL) then return end
    booted = true
  end
  local OFF = lcd.RGB(40, 47, 57)

  lcd.drawFilledRectangle(0, 0, W, H, BG)

  -- own header when the widget has the whole screen (app mode layout, no top bar);
  -- the EdgeTX menu button covers the 45 x 45 px in the top left corner
  local top, bh = 0, 46
  if H >= 300 then
    top, bh = 46, 48
    local d, tx = getDateTime(), num("tx-voltage")
    lcd.drawText(event == nil and 58 or 12, 13, w.name, BOLD + TXT)
    if w.packs then
      lcd.drawText(182, 13, w.pack and w.pack.label or (w.armed and "ohne Akku" or "Akku wählen"),
        w.pack and BLU or (w.armed and DIM or YEL))
    end
    lcd.drawText(W - 12, 13, string.format("%02d:%02d", d.hour, d.min), BOLD + RIGHT + TXT)
    lcd.drawText(W - 70, 13, string.format("Funke %.1f V", tx), RIGHT + (tx < 6.6 and YEL or DIM))
  end

  -- status banner
  local fill, fg, label = PANEL, DIM, "KEIN SIGNAL"
  if w.link and w.mode == "FAILSAFE" then fill, fg, label = RED, INK, "FAILSAFE"
  elseif w.armed then fill, fg, label = BLU, INK, "SCHARF"
  elseif w.ready and (w.pre or not w.block) then fg, label = GRN, "STARTKLAR"
  elseif w.link and w.block and (w.hard or not w.pre) then fg, label = RED, "ARM GESPERRT"
  elseif w.link and w.mode ~= "--" then fg, label = GRN, "GESICHERT"
  elseif w.link then fg, label = TXT, "VERBUNDEN" end
  lcd.drawFilledRectangle(0, top, W, bh, fill)
  lcd.drawText(12, top + math.floor((bh - 36) / 2), label, DBLSIZE + fg)
  if w.link and w.mode ~= "FAILSAFE" and w.mode ~= "--" then
    lcd.drawText(W - 12, top + math.floor((bh - 28) / 2), w.mode, MIDSIZE + RIGHT + (w.armed and INK or TXT))
  end

  if top > 0 and event == nil and not w.link then
    lcd.drawText(W - 12, top + 17, "Lange tippen: Menü", SMLSIZE + RIGHT + DIM)
  end

  -- left: cell voltage (or link quality without battery data), right: flight time
  local view = w.options.Ansicht or 0
  local lqBig = view == 2 and w.cell == 0
  local y = top + bh + (top > 0 and 6 or 10)
  local mid = math.floor(W / 2)
  local by = y + (top > 0 and 84 or 88)
  local lq = w.link and num("RQly") or 0
  local lc = lq < 50 and RED or (lq < 80 and YEL or BLU)
  local r1, r2 = num("1RSS"), num("2RSS")
  local rssi = r1
  if r2 ~= 0 and (r1 == 0 or r2 > r1) then rssi = r2 end
  local s = math.floor(w.time / 100)
  lcd.drawText(mid + 12, y, "FLUGZEIT", SMLSIZE + DIM)
  lcd.drawText(mid + 12, y + 14, string.format("%d:%02d", math.floor(s / 60), s % 60),
    XXLSIZE + TXT)
  if lqBig then
    lcd.drawText(12, y, "LINK QUALITY %", SMLSIZE + DIM)
    lcd.drawText(12, y + 14, w.link and tostring(lq) or "--", XXLSIZE + (w.link and lc or DIM))
    bar(12, by, mid - 24, 14, 12, lq / 100, lc, OFF)
    lcd.drawText(12, by + 18, "Verbindung zur Drohne", SMLSIZE + DIM)
    local sig = w.link and rssi ~= 0 and math.max(0, math.min(1, (rssi + 110) / 80)) or 0
    bar(mid + 12, by, mid - 24, 14, 12, sig, BLU, OFF)
    lcd.drawText(mid + 12, by + 18, w.link and string.format("Signal %d dBm", rssi) or "Signal --", SMLSIZE + DIM)
  else
    local cc = TXT
    local low, crit = limits(w)
    if w.cell > 0 and w.cell < crit + 0.01 then cc = RED
    elseif w.cell > 0 and w.cell < low + 0.01 then cc = YEL end
    if not w.link then cc = DIM end
    lcd.drawText(12, y, "VOLT / ZELLE", SMLSIZE + DIM)
    lcd.drawText(12, y + 14, w.cell > 0 and string.format("%.2f", w.cell) or "-.--", XXLSIZE + cc)
    local frac = math.max(0, math.min(1, (w.cell - 3.3) / 0.9))
    bar(12, by, mid - 24, 14, 12, frac, cc == TXT and BLU or cc, OFF)
    local pack = "Akku anstecken"
    if w.volt > 0 then
      pack = string.format("%dS  %.1fV  min %.2f", w.cells, w.volt, w.min)
    end
    lcd.drawText(12, by + 18, pack, SMLSIZE + DIM)
    bar(mid + 12, by, mid - 24, 14, 12, lq / 100, lc, OFF)
    lcd.drawText(mid + 12, by + 18, w.link and string.format("LQ %d%%  %d dBm", lq, rssi) or "LQ --", SMLSIZE + DIM)
  end

  -- bottom tiles depend on the view
  local ty = by + (top > 0 and 38 or 42)
  local th = H - ty - 6
  if th >= 38 then
    th = math.min(th, top > 0 and 80 or 62)
    local function val(f, name)
      return w.link and string.format(f, math.floor(num(name) + 0.5)) or "--"
    end
    local amp = w.link and string.format("%.1f A", num("Curr")) or "--"
    local tx = string.format("%.1f V", num("tx-voltage"))
    local mah = w.link and string.format("%d", math.floor(used(w) + 0.5)) or "--"
    local tiles
    local chk = w.check and w.time == 0 and w.check          -- before take-off
    if chk then tiles = chk
    elseif view == 0 then
      tiles = { { "STROM", amp }, { "MAH", mah }, { "SATS", val("%d", "Sats") },
        { "TEMPO", val("%d km/h", "GSpd") },
        { "HÖHE", num("Alt") ~= 0 and val("%d m", "Alt") or val("%d m", "GAlt") } }
    elseif view == 1 then
      tiles = { { "STROM", amp }, { "MAH", mah },
        { "SENDELEISTUNG", val("%d mW", "TPWR") }, top == 0 and { "SENDER", tx } or nil }
    else
      tiles = { { "SENDELEISTUNG", val("%d mW", "TPWR") }, { "SNR", val("%d dB", "RSNR") },
        top == 0 and { "SENDER", tx } or { "MAH", mah } }
    end
    local n = #tiles
    local tw = math.floor((W - 24 - (n - 1) * 6) / n)
    for i, t in ipairs(tiles) do
      local x = 12 + (i - 1) * (tw + 6)
      lcd.drawFilledRectangle(x, ty, tw, th, PANEL)
      lcd.drawText(x + 7, ty + 3, t[1], SMLSIZE + DIM)
      if chk then
        local col = t[3] == 2 and GRN or (t[3] == 1 and YEL or RED)
        lcd.drawFilledRectangle(x, ty, 4, th, col)
        lcd.drawFilledCircle(x + tw - 13, ty + 13, 6, col)
        lcd.drawText(x + 10, ty + th - 24, t[2], BOLD + (t[3] == 2 and TXT or col))
      else
        lcd.drawText(x + 7, ty + th - 24, t[2], BOLD + TXT)
      end
    end
  end
end

return { name = "FullSend", options = options, create = create,
  update = update, refresh = refresh, background = background }
