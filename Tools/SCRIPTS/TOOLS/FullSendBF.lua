local toolName = "TNS|6 BETAFLIGHT|TNE"
-- PIDs, rates, filters and OSD of the connected Betaflight drone, MSP over CRSF.
-- Every page is read as a whole, only touched bytes are changed and written back, so
-- unknown fields always keep their value. Offsets: Betaflight msp.c, MSP API 1.46-1.48.

local API, STATUS, SELECT, SAVE = 1, 150, 210, 250
local PID, ADV, FILT, RC, SIMP, OSD, CANVAS = 112, 94, 92, 111, 140, 84, 189
local SETCMD = { [PID] = 202, [ADV] = 95, [FILT] = 93, [RC] = 204, [SIMP] = 141, [OSD] = 85 }
local TIMEOUT, MAXTRY = 150, 8

local seq, queue, cur = 0, {}, nil
local rx = nil
local tasks = {}                         -- larger work in small parts, one per screen refresh
local dirt = {}                          -- number of changed bytes per command
local data, orig, undo = {}, {}, nil      -- payload per command: edited, as read, before last save
local info = nil                          -- api, pid profile, rate profile
local tab, items, focus, edit, cell = 1, {}, 1, false, nil
local msg, msgCol, busy, linked, warnAt = "", "dim", false, false, -1000
local el, page, name = 1, 0, ""
local C

-- { label, command, offset, bytes, min, max, small step, big step, format }
local function hz(l, c, o, n, lo, hi) return { l, c, o, n, lo, hi, 5, 50, lo == 0 and "off" or nil } end
local PIDS = {
  { "ROLL", { "", PID, 0, 1, 0, 250 }, { "", PID, 1, 1, 0, 250 }, { "", PID, 2, 1, 0, 250 }, { "", ADV, 39, 1, 0, 250 }, { "", ADV, 32, 2, 0, 1000 } },
  { "PITCH", { "", PID, 3, 1, 0, 250 }, { "", PID, 4, 1, 0, 250 }, { "", PID, 5, 1, 0, 250 }, { "", ADV, 40, 1, 0, 250 }, { "", ADV, 34, 2, 0, 1000 } },
  { "YAW", { "", PID, 6, 1, 0, 250 }, { "", PID, 7, 1, 0, 250 }, { "", PID, 8, 1, 0, 250 }, { "", ADV, 41, 1, 0, 250 }, { "", ADV, 36, 2, 0, 1000 } },
}
local RATES = {
  { "ROLL", { "", RC, 0, 1, 1, 255, 1, 10, "rc" }, { "", RC, 2, 1, 0, 255, 1, 10, "su" }, { "", RC, 1, 1, 0, 100, 1, 10, "c" } },
  { "PITCH", { "", RC, 12, 1, 1, 255, 1, 10, "rc" }, { "", RC, 3, 1, 0, 255, 1, 10, "su" }, { "", RC, 13, 1, 0, 100, 1, 10, "c" } },
  { "YAW", { "", RC, 11, 1, 1, 255, 1, 10, "rc" }, { "", RC, 4, 1, 0, 255, 1, 10, "su" }, { "", RC, 10, 1, 0, 100, 1, 10, "c" } },
}
local GAS = {
  { "GAS MITTE", RC, 6, 1, 0, 100, 1, 10, "c" }, { "GAS EXPO", RC, 7, 1, 0, 100, 1, 10, "c" },
  { "GAS LIMIT", RC, 14, 1, 0, 2, 1, 1, { "AUS", "SKALIERT", "GEKAPPT" } }, { "LIMIT %", RC, 15, 1, 25, 100 },
}
local ONOFF = { "AUS", "AN" }
local TILES = {
  [1] = {
    { "SLIDER", SIMP, 0, 1, 0, 2, 1, 1, { "AUS", "NUR R+P", "AN" } }, { "MASTER %", SIMP, 1, 1, 10, 200, 5, 10 },
    { "P + I %", SIMP, 5, 1, 10, 200, 5, 10 }, { "I %", SIMP, 3, 1, 10, 200, 5, 10 },
    { "D %", SIMP, 4, 1, 10, 200, 5, 10 }, { "D MAX %", SIMP, 6, 1, 0, 200, 5, 10 },
    { "FEEDFORWARD %", SIMP, 7, 1, 0, 200, 5, 10 }, { "PITCH D %", SIMP, 2, 1, 10, 200, 5, 10 },
    { "PITCH P + I %", SIMP, 8, 1, 10, 200, 5, 10 }, { "GYRO SLIDER", SIMP, 35, 1, 0, 1, 1, 1, ONOFF },
    { "GYROFILTER %", SIMP, 36, 1, 10, 200, 5, 10 }, { "D-SLIDER", SIMP, 17, 1, 0, 1, 1, 1, ONOFF },
    { "D-FILTER %", SIMP, 18, 1, 10, 200, 5, 10 },
  },
  [4] = {
    hz("GYRO 1 MIN", FILT, 29, 2, 0, 1000), hz("GYRO 1 MAX", FILT, 31, 2, 0, 1000),
    hz("GYRO 1 FEST", FILT, 20, 2, 0, 1000), hz("GYRO 2", FILT, 22, 2, 0, 1000),
    hz("D 1 MIN", FILT, 33, 2, 0, 1000), hz("D 1 MAX", FILT, 35, 2, 0, 1000),
    hz("D 1 FEST", FILT, 1, 2, 0, 1000), hz("D 2", FILT, 26, 2, 0, 1000),
    { "NOTCH ANZAHL", FILT, 48, 1, 0, 5, 1, 1, "off" }, { "NOTCH Q", FILT, 39, 2, 1, 1000, 10, 50 },
    hz("NOTCH MIN", FILT, 41, 2, 20, 250), hz("NOTCH MAX", FILT, 45, 2, 200, 1000),
    { "RPM OBERTÖNE", FILT, 43, 1, 0, 3, 1, 1, "off" }, hz("RPM MIN", FILT, 44, 1, 30, 200),
    hz("YAW FILTER", FILT, 3, 2, 0, 500),
  },
  [5] = {
    { "TPA %", ADV, 58, 1, 0, 100, 5, 10 }, { "TPA AB GAS", ADV, 59, 2, 1000, 2000, 10, 50 },
    { "ANTI GRAVITY", ADV, 21, 2, 0, 250, 1, 10, "t" }, { "I RELAX", ADV, 46, 1, 1, 50 },
    { "GAS BOOST", ADV, 30, 1, 0, 100 }, { "LEERLAUF RPM", ADV, 49, 1, 0, 200, 1, 10, "rpm" },
    { "MOTOR LIMIT %", ADV, 47, 1, 1, 100, 1, 10 }, { "SAG AUSGLEICH", ADV, 55, 1, 0, 150, 5, 10 },
    { "SCHUB LINEAR", ADV, 56, 1, 0, 150, 5, 10 }, { "ANGLE MAX", ADV, 17, 1, 10, 80 },
    { "FF BOOST", ADV, 52, 1, 0, 50 }, { "FF GLÄTTUNG", ADV, 51, 1, 0, 95 },
    { "FF JITTER", ADV, 54, 1, 0, 20 }, { "FF ÜBERGANG", ADV, 8, 1, 0, 100 },
    { "D MAX GAIN", ADV, 42, 1, 0, 100 }, { "D MAX VORLAUF", ADV, 43, 1, 0, 200 },
  },
}
local NEED = { { SIMP }, { PID, ADV }, { RC }, { FILT }, { ADV }, { OSD, CANVAS } }
local TABS = { "SLIDER", "PID", "RATES", "FILTER", "EXTRAS", "OSD" }

-- OSD elements: { index in Betaflight, name, text in the preview }
local ELEMENTS = {
  { 1, "Akku Volt", "16.4V" }, { 22, "Zelle Volt", "4.10V" }, { 11, "Strom", "12.3A" }, { 12, "mAh", "1234m" },
  { 28, "Akku Balken", "[======]" }, { 5, "Timer 1", "T1 03:21" }, { 6, "Timer 2", "T2 02:10" },
  { 21, "Warnungen", "WARNUNG" }, { 7, "Flugmodus", "ACRO" }, { 29, "Gesichert", "DISARMED" },
  { 46, "Link LQ", "LQ 99" }, { 55, "RSSI dBm", "-60dB" }, { 0, "RSSI %", "R99" }, { 65, "SNR", "S10" },
  { 61, "Sender mW", "100mW" }, { 9, "Gas", "T45" }, { 8, "Drohnenname", "NAME" }, { 50, "Pilotname", "PILOT" },
  { 10, "VTX Kanal", "R:1:25" }, { 3, "Horizont", "---" }, { 2, "Fadenkreuz", "-+-" }, { 14, "Satelliten", "S12" },
  { 13, "GPS Tempo", "45km" }, { 15, "Höhe", "12.0M" }, { 30, "Heimpfeil", "^" }, { 31, "Heim Meter", "H123" },
  { 47, "Strecke", "1.2km" }, { 24, "Breitengrad", "52.12345" }, { 23, "Längengrad", "8.12345" },
  { 34, "Kompass", "N..E..S" }, { 33, "Steigen", "V1.2" }, { 32, "Kurs", "180" }, { 58, "Effizienz", "80m/k" },
  { 19, "Watt", "123W" }, { 40, "FC Temp", "45C" }, { 35, "ESC Temp", "E40C" }, { 20, "Profil", "1-1" },
  { 42, "G-Kraft", "1.0G" }, { 48, "Stick links", "+" }, { 49, "Stick rechts", "+" }, { 38, "Uhrzeit", "12:34" },
  { 59, "Flüge", "#123" }, { 45, "Flip-Pfeil", "^" },
}

-- ---------- MSP ----------
local function request(cmd, data, cb)
  queue[#queue + 1] = { cmd = cmd, data = data or {}, cb = cb, try = 0 }
end

local function send(r)
  -- status(1) size(1) cmd(1) data; 8 bytes per CRSF chunk
  local body = { #r.data, r.cmd }
  for i = 1, #r.data do body[#body + 1] = r.data[i] end
  local frames, i = {}, 1
  while i <= #body do
    local f = { 0xC8, 0xEA, 32 + seq + (i == 1 and 16 or 0) }
    seq = (seq + 1) % 16
    for _ = 1, 7 do
      if i <= #body then f[#f + 1] = body[i]; i = i + 1 end
    end
    frames[#frames + 1] = f
  end
  r.frames, r.kind = frames, (#r.data > 0) and 0x7C or 0x7A
end

local function receive(d)
  if d[1] ~= 0xEA or d[2] ~= 0xC8 or not d[3] then return end
  local st, i = d[3], 4
  local s = st % 16
  if math.floor(st / 16) % 2 == 1 then
    rx = { size = d[4] or 0, cmd = d[5], err = st >= 128, buf = {}, seq = s }
    i = 6
    if rx.size == 255 and not rx.err then      -- long answer (OSD): 16 bit size follows
      rx.size = (d[6] or 0) + (d[7] or 0) * 256
      i = 8
    end
  else
    if not rx or s ~= (rx.seq + 1) % 16 then rx = nil return end
    rx.seq = s
  end
  while i <= #d and #rx.buf < rx.size do rx.buf[#rx.buf + 1] = d[i]; i = i + 1 end
  if #rx.buf >= rx.size then
    local r = rx
    rx = nil
    if cur and r.cmd == cur.cmd then
      local cb = cur.cb
      cur = nil
      if cb then cb(r.buf, r.err) end
    end
  end
end

local function pump()
  for _ = 1, 3 do
    local c, d = crossfireTelemetryPop()
    if c == nil then break end
    if c == 0x7B then receive(d) end
  end
  local now = getTime()
  if cur == nil and #queue > 0 then
    cur = table.remove(queue, 1)
    cur.at = 0
  end
  if cur then
    if cur.frames and #cur.frames > 0 then
      if crossfireTelemetryPush() and crossfireTelemetryPush(cur.kind, cur.frames[1]) then
        table.remove(cur.frames, 1)
        cur.at = now
      end
    elseif cur.at == 0 or now - cur.at > TIMEOUT then
      if cur.try >= MAXTRY then
        cur, queue, rx, tasks = nil, {}, nil, {}
        busy = false
        msg, msgCol = "Keine Antwort, LADEN drücken", "red"
      else
        cur.try = cur.try + 1
        send(cur)
      end
    end
  end
end

local function disarmed()
  local fm = getValue("FM")
  if type(fm) ~= "string" or fm == "" then return false end
  local t = string.sub(fm, -1)
  return fm ~= "!FS!" and (t == "*" or t == "!" or t == "?")
end

-- ---------- data ----------
local function say(t, c) msg, msgCol = t, c or "dim" end

local function rd(b, o, n) return (b[o + 1] or 0) + (n == 2 and (b[o + 2] or 0) * 256 or 0) end

local function get(f) return rd(data[f[2]], f[3], f[4]) end

local function has(f) return data[f[2]] and #data[f[2]] >= f[3] + f[4] end

local function changed(f) return get(f) ~= rd(orig[f[2]], f[3], f[4]) end

local function copy(b)
  local c = {}
  for i = 1, #b do c[i] = b[i] end
  return c
end

local function dirty(c) return data[c] ~= nil and (dirt[c] or 0) > 0 end

local function anyDirty()
  for c in pairs(SETCMD) do if dirty(c) then return true end end
  return false
end

local function put1(c, i, v)
  local a, b = data[c], orig[c][i]
  dirt[c] = (dirt[c] or 0) + (v ~= b and 1 or 0) - (a[i] ~= b and 1 or 0)
  a[i] = v
end

local function put(c, o, n, v)
  put1(c, o + 1, v % 256)
  if n == 2 then put1(c, o + 2, math.floor(v / 256)) end
end

local function set(f, v)
  if busy or not has(f) then return end
  v = math.max(f[5], math.min(f[6], v))
  if v == get(f) then return end
  -- sliders recalculate PIDs and filters on the drone: never mix with manual edits
  if f[2] == SIMP and (dirty(PID) or dirty(ADV) or dirty(FILT)) then
    return say("Erst PID/FILTER speichern oder LADEN drücken", "yel")
  elseif f[2] ~= SIMP and f[2] ~= RC and dirty(SIMP) then
    return say("Erst SLIDER speichern oder LADEN drücken", "yel")
  end
  put(f[2], f[3], f[4], v)
  if f[2] == FILT and f[3] == 20 then put(FILT, 0, 1, math.min(v, 255)) end   -- old copy of the field
  say(anyDirty() and "Geändert, noch nicht gespeichert" or "Bereit", anyDirty() and "yel" or "grn")
end

local function load(c, done)
  request(c, nil, function(b, err)
    dirt[c] = 0
    if err or (#b == 0 and c ~= CANVAS) then
      say("Diese Seite kann die Drohne nicht", "red")
      data[c], orig[c] = nil, nil
    else data[c], orig[c] = b, copy(b) end
    if done then done() end
  end)
end

local function need()
  if not info then return end
  local want, last = {}, nil
  for _, c in ipairs(NEED[tab]) do if not data[c] then want[#want + 1] = c end end
  if #want == 0 then return end
  say("Lese Drohne aus ...")
  for i, c in ipairs(want) do
    load(c, i == #want and function()
      if msgCol ~= "red" then say("Bereit", "grn") end
    end or nil)
  end
end

local function readStatus(b)
  return #b >= 15 and { p = b[11], np = b[14], r = b[15] } or nil
end

local function reload()
  queue, cur, rx, data, orig, info, dirt, tasks = {}, nil, nil, {}, {}, nil, {}, {}
  busy, cell, edit, focus, items = false, nil, false, 1, {}
  say("Lese Drohne aus ...")
  request(API, nil, function(a, e1)
    request(STATUS, nil, function(b, e2)
      local s = not e1 and not e2 and readStatus(b)
      if not s then return say("Drohne antwortet nicht richtig", "red") end
      info = s
      info.api = (a[2] or 0) * 100 + (a[3] or 0)
      info.ok = info.api >= 146 and info.api <= 148
      need()
    end)
  end)
end

local function later(f) tasks[#tasks + 1] = f end

-- every save first writes the old values to the SD card
local function backup(list)
  local d = getDateTime()
  local file = "/LOGS/bf_" .. string.gsub(name, "%W", "_") .. ".txt"
  for _, c in ipairs(list) do
    local old, t = orig[c], {}
    t[1] = string.format("%04d-%02d-%02d %02d:%02d,cmd %d,profil %d,rate %d,", d.year, d.mon, d.day, d.hour,
      d.min, c, info.p + 1, info.r + 1)
    for from = 1, #old, 80 do
      later(function()
        for i = from, math.min(from + 79, #old) do t[#t + 1] = string.format("%02X", old[i]) end
      end)
    end
    later(function()
      local f = io.open(file, "a")
      if not f then return end
      io.write(f, table.concat(t) .. "\n")
      io.close(f)
    end)
  end
end

local function fail(t) busy = false; queue, tasks = {}, {}; say(t, "red") end

local function finishSave(list, want)
  request(SAVE, nil, function(_, e)
    if e then return fail("Speichern abgelehnt") end
    local same = true
    for i, c in ipairs(list) do
      request(c, nil, function(b, e2)
        if e2 or #b ~= #want[c] then return fail("Prüfung fehlgeschlagen, bitte LADEN") end
        later(function()
          for k = 1, #b do
            if want[c][k] ~= orig[c][k] and b[k] ~= want[c][k] then same = false end
          end
        end)
        later(function()
        undo = undo or {}
        undo[c] = orig[c]
        data[c], orig[c], dirt[c] = b, copy(b), 0
        if i < #list then return end
        busy = false
        if undo[SIMP] then for _, x in ipairs({ PID, ADV, FILT }) do data[x], orig[x] = nil, nil end end
        need()
        if same then say("Gespeichert und geprüft", "grn")
        else say("Gespeichert, die Drohne hat Werte angepasst", "yel") end
        playTone(1400, 120, 30)
        playTone(1900, 160, 0)
        end)
      end)
    end
  end)
end

local function save()
  if busy or cur or #queue > 0 or #tasks > 0 or not info then return end
  if not anyDirty() then return say("Nichts geändert") end
  if not info.ok then return say("Unbekannte Betaflight-Version: nur ansehen", "red") end
  if not disarmed() then return say("Nur wenn die Drohne GESICHERT ist", "red") end
  local list, want = {}, {}
  for _, c in ipairs({ SIMP, PID, ADV, FILT, RC, OSD }) do
    if dirty(c) then list[#list + 1] = c; want[c] = copy(data[c]) end
  end
  busy, edit = true, false
  say("Speichere ...", "yel")
  -- profile may have been switched by a flight mode switch since reading
  request(STATUS, nil, function(b, e)
    local s = not e and readStatus(b)
    if not s or s.p ~= info.p or s.r ~= info.r then return fail("Profil hat gewechselt, bitte LADEN") end
    backup(list)
    undo = nil
    local jobs = {}
    for _, c in ipairs(list) do
      if c == OSD then
        for from = 0, want[OSD][8] - 1, 30 do
          later(function()
            for i = from, math.min(from + 29, want[OSD][8] - 1) do
              local lo, hi = want[OSD][11 + i * 2], want[OSD][12 + i * 2]
              if lo ~= orig[OSD][11 + i * 2] or hi ~= orig[OSD][12 + i * 2] then
                jobs[#jobs + 1] = { SETCMD[OSD], { i, lo, hi } }
              end
            end
          end)
        end
      else jobs[#jobs + 1] = { SETCMD[c], want[c] } end
    end
    later(function()
      for i, j in ipairs(jobs) do
        request(j[1], j[2], function(_, e2)
          if e2 then return fail("Drohne hat abgelehnt, bitte LADEN") end
          if i == #jobs then finishSave(list, want) end
        end)
      end
    end)
  end)
end

local function takeBack()
  for c, b in pairs(undo) do
    if data[c] and #b == #data[c] then
      for i = 1, #b do if b[i] ~= data[c][i] then put1(c, i, b[i]) end end
    end
  end
  undo = nil
  say("Alte Werte geladen, jetzt SPEICHERN", "yel")
end

local function profile(rate)
  if busy or not info or cur or #queue > 0 then return end
  if anyDirty() then return say("Erst speichern oder LADEN drücken", "yel") end
  if not disarmed() then return say("Nur wenn die Drohne GESICHERT ist", "red") end
  local n = rate and (info.r + 1) % 4 or (info.p + 1) % math.max(info.np, 1)
  busy = true
  request(SELECT, { rate and 128 + n or n }, function(_, e)
    busy, undo = false, nil
    if e then return say("Profilwechsel abgelehnt", "red") end
    reload()
  end)
end

-- ---------- OSD ----------
local function osdProfile()
  local b = data[OSD]
  local p = 10 + b[8] * 2
  p = p + 1 + (b[p + 1] or 0)                  -- statistics
  p = p + 1 + (b[p + 1] or 0) * 2 + 7          -- timers, warnings
  local n = b[p + 2] or 0
  return n >= 1 and n <= 3 and n or 1
end

local function canvas()
  local c = data[CANVAS]
  if c and (c[1] or 0) >= 20 and (c[2] or 0) >= 10 then return c[1], c[2] end
  if data[OSD][2] == 3 then return 53, 20 end
  return 30, data[OSD][2] == 2 and 13 or 16
end

local function pos(i) return rd(data[OSD], 10 + i * 2, 2) end

local function xy(v)
  return v % 32 + (math.floor(v / 1024) % 2) * 32, math.floor(v / 32) % 32
end

local function move(e, x, y)
  if busy then return end
  local w, h = canvas()
  x = math.max(0, math.min(w - #e[3], x))
  y = math.max(0, math.min(h - 1, y))
  local v = pos(e[1])
  put(OSD, 10 + e[1] * 2, 2, v - v % 2048 + x % 32 + y * 32 + (x >= 32 and 1024 or 0))
  say(anyDirty() and "Geändert, noch nicht gespeichert" or "Bereit", anyDirty() and "yel" or "grn")
end

local function visible(e, bit) return math.floor(pos(e[1]) / bit) % 2 == 1 end

-- ---------- UI ----------
local function button(x, y, w, h, kind, val, label, on, col)
  items[#items + 1] = { x = x, y = y, w = w, h = h, kind = kind, val = val }
  lcd.drawFilledRectangle(x, y, w, h, on and C.blu or C.panel)
  if focus == #items then
    lcd.drawRectangle(x, y, w, h, C.txt)
    lcd.drawRectangle(x + 1, y + 1, w - 2, h - 2, C.txt)
  end
  if label then
    lcd.drawText(x + math.floor(w / 2), y + math.floor(h / 2) - 10, label, BOLD + CENTER + (on and C.bg or col or C.txt))
  end
end

local function show(f, v)
  local k = f[9]
  if type(k) == "table" then return k[v + 1] or tostring(v) end
  local t = rd(data[RC] or {}, 22, 1)          -- rates type: 0 Betaflight, 2 KISS, 3 Actual
  if k == "c" or ((k == "rc" or k == "su") and (t == 0 or t == 2)) then return string.format("%.2f", v / 100) end
  if (k == "rc" or k == "su") and t == 3 then return tostring(v * 10) end
  if k == "t" then return string.format("%.1f", v / 10) end
  if k == "rpm" then return v == 0 and "aus" or tostring(v * 100) end
  if k == "off" and v == 0 then return "aus" end
  return tostring(v)
end

local function field(x, y, w, h, f)
  if not has(f) then return end
  local v, mod = get(f), changed(f)
  items[#items + 1] = { x = x, y = y, w = w, h = h, kind = "field", val = f }
  local on = cell == f
  lcd.drawFilledRectangle(x, y, w, h, on and C.blu or C.panel)
  if mod then lcd.drawFilledRectangle(x, y, 4, h, C.yel) end
  if focus == #items then lcd.drawRectangle(x, y, w, h, edit and C.yel or C.txt) end
  local fg = on and C.bg or (mod and C.yel or C.txt)
  if f[1] == "" then
    lcd.drawText(x + math.floor(w / 2), y + math.floor(h / 2) - 10, show(f, v), BOLD + CENTER + fg)
  else
    lcd.drawText(x + 7, y + 2, f[1], SMLSIZE + (on and C.bg or C.dim))
    lcd.drawText(x + 7, y + 18, show(f, v), BOLD + fg)
  end
end

local function table3(rows, heads, h)
  local n = #heads
  local w = math.floor((456 - 70) / n)
  for i, t in ipairs(heads) do lcd.drawText(82 + (i - 1) * w + math.floor((w - 6) / 2), 72, t, SMLSIZE + CENTER + C.dim) end
  for r, row in ipairs(rows) do
    local y = 90 + (r - 1) * (h + 5)
    lcd.drawText(12, y + math.floor(h / 2) - 10, row[1], BOLD + C.txt)
    for i = 2, #row do field(82 + (i - 2) * w, y, w - 6, h, row[i]) end
  end
  return w
end

-- full stick rotation speed for Betaflight type rates
local function maxRate(row)
  local rc, su = get(row[2]) / 100, get(row[3]) / 100
  if rc > 2 then rc = rc + 14.54 * (rc - 2) end
  return math.floor(math.min(1998, 200 * rc / math.max(0.01, 1 - math.min(su, 0.99))))
end

local function drawOsd()
  local w, h = canvas()
  local cw, ch = math.floor(300 / w), math.floor(168 / h)
  local x0, y0, bit = 12, 74, 2 ^ (10 + osdProfile())
  items[#items + 1] = { x = x0, y = y0, w = cw * w, h = ch * h, kind = "screen", val = { cw, ch } }
  lcd.drawFilledRectangle(x0, y0, cw * w, ch * h, C.panel)
  if focus == #items then lcd.drawRectangle(x0, y0, cw * w, ch * h, C.txt) end
  local n = data[OSD][8]
  local sel = ELEMENTS[el]
  for i, e in ipairs(ELEMENTS) do
    if e[1] < n and i ~= el and visible(e, bit) then
      local x, y = xy(pos(e[1]))
      if x < w and y < h then lcd.drawText(x0 + x * cw, y0 + y * ch - 3, e[3], SMLSIZE + C.dim) end
    end
  end
  if sel[1] < n then
    local x, y = xy(pos(sel[1]))
    x, y = math.min(x, w - 1), math.min(y, h - 1)
    local on = visible(sel, bit)
    lcd.drawText(x0 + x * cw, y0 + y * ch - 3, sel[3], SMLSIZE + (on and C.blu or C.txt))
    lcd.drawRectangle(x0 + x * cw - 2, y0 + y * ch - 3, math.max(math.min(#sel[3], w - x) * cw, #sel[3] * 7) + 4, 17, on and C.blu or C.dim)
  end
  for r = 1, 5 do
    local i = page * 5 + r
    local e = ELEMENTS[i]
    if e and e[1] < n then
      local y = 74 + (r - 1) * 28
      button(322, y, 146, 25, "elem", i, nil, el == i)
      local mod = pos(e[1]) ~= rd(orig[OSD], 10 + e[1] * 2, 2)
      lcd.drawText(344, y + 3, e[2], (el == i and C.bg or (mod and C.yel or C.txt)))
      lcd.drawFilledRectangle(329, y + 8, 9, 9, visible(e, bit) and C.grn or C.off)
    end
  end
  local pages = math.ceil(#ELEMENTS / 5)
  button(322, 215, 46, 28, "page", -1, "<")
  lcd.drawText(395, 220, string.format("%d/%d", page + 1, pages), CENTER + C.dim)
  button(422, 215, 46, 28, "page", 1, ">")
end

local function draw()
  local W = LCD_W
  lcd.clear(C.bg)
  lcd.drawFilledRectangle(0, 34, W, 2, C.blu)
  lcd.drawText(12, 4, "BETAFLIGHT", MIDSIZE + C.txt)
  items = {}
  if not linked then
    lcd.drawText(240, 130, "Keine Verbindung zur Drohne", MIDSIZE + CENTER + C.txt)
    lcd.drawText(240, 168, "Drohne einschalten, passendes Modell wählen", SMLSIZE + CENTER + C.dim)
    return
  end
  if not info then
    lcd.drawText(240, 130, msg, MIDSIZE + CENTER + C[msgCol])
    button(160, 200, 160, 42, "load", 0, "LADEN")
    return
  end
  lcd.drawText(164, 11, name, SMLSIZE + C.dim)
  for i, t in ipairs(TABS) do
    button(12 + (i - 1) * 76, 40, 73, 28, "tab", i, t, tab == i)
  end
  local ready = true
  for _, c in ipairs(NEED[tab]) do if not data[c] then ready = false end end
  if not ready then lcd.drawText(240, 140, msg, CENTER + C[msgCol])
  elseif tab == 2 then
    table3(PIDS, { "P", "I", "D", "D MAX", "FF" }, 40)
  elseif tab == 3 then
    local t = rd(data[RC], 22, 1)
    local w = table3(RATES, t == 3 and { "MITTE", "MAX", "EXPO", "" } or { "RC RATE", "SUPER", "EXPO", t == 0 and "MAX °/s" or "" }, 32)
    if t == 0 then
      for r, row in ipairs(RATES) do
        lcd.drawText(82 + 3 * w + math.floor((w - 6) / 2), 90 + (r - 1) * 37 + 6, tostring(maxRate(row)), CENTER + C.blu)
      end
    end
    for i, f in ipairs(GAS) do field(12 + (i - 1) * 115, 204, 111, 38, f) end
  elseif tab == 6 then drawOsd()
  else
    for i, f in ipairs(TILES[tab]) do
      field(12 + ((i - 1) % 4) * 115, 74 + math.floor((i - 1) / 4) * 43, 111, 39, f)
    end
  end
  button(W - 150, 4, 66, 26, "prof", false, "PID " .. (info.p + 1))
  button(W - 80, 4, 72, 26, "prof", true, "RATE " .. (info.r + 1))
  if tab == 6 then
    if data[OSD] then
      button(12, 252, 46, 38, "move", { -1, 0 }, "<")
      button(62, 252, 46, 38, "move", { 1, 0 }, ">")
      button(112, 252, 54, 38, "move", { 0, -1 }, "AUF")
      button(170, 252, 58, 38, "move", { 0, 1 }, "AB")
      local e = ELEMENTS[el]
      button(232, 252, 72, 38, "vis", 0, e[1] < data[OSD][8] and visible(e, 2 ^ (10 + osdProfile())) and "AUS" or "AN")
    end
  else
    local s, b = cell and cell[7] or 1, cell and cell[8] or 10
    button(12, 252, 48, 38, "step", -b, "-" .. b)
    button(64, 252, 48, 38, "step", -s, "-" .. s)
    if cell and has(cell) then
      lcd.drawText(160, 252, show(cell, get(cell)), BOLD + CENTER + (changed(cell) and C.yel or C.txt))
      if changed(cell) then
        lcd.drawText(160, 273, "war " .. show(cell, rd(orig[cell[2]], cell[3], cell[4])), SMLSIZE + CENTER + C.dim)
      end
    else lcd.drawText(160, 262, "Wert antippen", SMLSIZE + CENTER + C.dim) end
    button(208, 252, 46, 38, "step", s, "+" .. s)
    button(258, 252, 46, 38, "step", b, "+" .. b)
  end
  local d = anyDirty()
  if undo and not d and not busy then button(310, 252, 60, 38, "undo", 0, "UNDO")
  else button(310, 252, 60, 38, "load", 0, "LADEN") end
  button(374, 252, 94, 38, "save", 0, busy and "WARTE" or "SPEICHERN", d and not busy, C.dim)
  lcd.drawText(12, 298, msg, SMLSIZE + C[msgCol])
  local hint = ""
  if tab == 1 then hint = "Überschreibt von Hand gesetzte PIDs"
  elseif tab == 4 then hint = "Danach kurz fliegen, Motoren fühlen"
  elseif tab == 6 then hint = "Ins Bild tippen: dahin schieben" end
  lcd.drawText(W - 12, 298, hint, SMLSIZE + RIGHT + C.dim)
end

local function press(it, touch)
  if not it then return end
  local k, v = it.kind, it.val
  if k == "load" then if not busy then undo = nil; reload() end
  elseif k == "save" then save()
  elseif k == "undo" then takeBack()
  elseif k == "prof" then profile(v)
  elseif k == "tab" then
    if busy then return end
    tab, cell, edit = v, nil, false
    need()
  elseif k == "field" then
    if touch then cell, edit = v, false
    else cell, edit = v, not edit end
  elseif k == "step" then if cell then set(cell, get(cell) + v) end
  elseif k == "elem" then el = v
  elseif k == "page" then page = (page + v) % math.ceil(#ELEMENTS / 5); el = page * 5 + 1
  elseif data[OSD] and ELEMENTS[el][1] < data[OSD][8] then
    local e = ELEMENTS[el]
    local x, y = xy(pos(e[1]))
    if k == "move" then move(e, x + v[1], y + v[2])
    elseif k == "screen" and touch then
      move(e, math.floor((touch.x - it.x) / v[1]), math.floor((touch.y - it.y) / v[2]))
    elseif k == "vis" and not busy then
      local bit, p = 2 ^ (10 + osdProfile()), pos(e[1])
      put(OSD, 10 + e[1] * 2, 2, math.floor(visible(e, bit) and p - bit or p + bit))
      say("Geändert, noch nicht gespeichert", "yel")
    end
  end
end

local function init()
  name = model.getInfo().name or "?"
  C = { bg = lcd.RGB(11, 13, 17), panel = lcd.RGB(24, 29, 36), txt = lcd.RGB(240, 243, 248),
    dim = lcd.RGB(140, 150, 164), blu = lcd.RGB(64, 160, 255), off = lcd.RGB(60, 70, 84),
    yel = lcd.RGB(255, 216, 74), red = lcd.RGB(255, 60, 50), grn = lcd.RGB(110, 210, 120) }
end

local function run(event, touch)
  local l = (getRSSI() or 0) > 0
  if l and not linked then linked = true; undo = nil; reload() end
  if not l and linked then
    linked, info, cur, queue, rx, busy = false, nil, nil, {}, nil, false
    data, orig, dirt, tasks, cell, edit, undo = {}, {}, {}, {}, nil, false, nil
  end
  if #tasks > 0 then table.remove(tasks, 1)()
  elseif linked then pump() end
  if event == EVT_VIRTUAL_EXIT then
    if edit then edit = false
    elseif busy then say("Speichere noch ...", "yel")
    elseif anyDirty() and getTime() - warnAt > 300 then
      warnAt = getTime()
      say("Nicht gespeichert! Nochmal RTN: verwerfen", "red")
    else return 1 end
  elseif event == EVT_TOUCH_TAP and touch then
    for i, it in ipairs(items) do
      if touch.x >= it.x and touch.x < it.x + it.w and touch.y >= it.y and touch.y < it.y + it.h then
        focus = i
        press(it, touch)
        break
      end
    end
  elseif edit and cell and (event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV) then
    set(cell, get(cell) + (cell[7] or 1) * (event == EVT_VIRTUAL_NEXT and 1 or -1))
  elseif #items > 0 then
    if event == EVT_VIRTUAL_NEXT then focus = focus % #items + 1
    elseif event == EVT_VIRTUAL_PREV then focus = (focus - 2) % #items + 1
    elseif event == EVT_VIRTUAL_ENTER then press(items[focus]) end
  end
  draw()
  return 0
end

return { init = init, run = run }
