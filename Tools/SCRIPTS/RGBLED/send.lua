-- FULL SEND gimbal light: two rings of 10 LEDs (0-9 right, 10-19 left), 20-25 switches.
-- Settings come from the tool "7 LICHT" as one number, digits:
-- ground effect, ground colour, flight effect, flight colour, brightness, speed, warnings
local FILE, DEFAULT = "/LOGS/licht.txt", 3141331
local SHM_CFG, SHM_VIEW, SHM_BAT = 9, 10, 11   -- settings, flight preview, battery from the cockpit
local TWO = 2 * math.pi
local last, stored = -10, nil
local r, g, b = {}, {}, {}

local COLORS = { { 0, 60, 255 }, { 70, 160, 255 }, { 0, 220, 170 }, { 0, 220, 40 },
  { 255, 230, 200 }, { 255, 0, 0 }, { 150, 0, 255 } }   -- 8: rainbow

local function decode(v)
  local c = {}
  for i = 7, 1, -1 do c[i] = v % 10; v = math.floor(v / 10) end
  local max = { 8, 8, 8, 8, 5, 5, 1 }
  for i = 1, 7 do
    if c[i] > max[i] or (i < 7 and c[i] < 1) then return nil end
  end
  return v == 0 and c or nil
end

local function load()
  local v = getShmVar(SHM_CFG)
  if v and v > 0 and decode(v) then return v end
  if not stored then
    local f = io.open(FILE, "r")
    if f then
      stored = tonumber(string.match(io.read(f, 12) or "", "^%d+"))
      io.close(f)
    end
    if not stored or not decode(stored) then stored = DEFAULT end
  end
  return stored
end

local function hue(h)
  h = (h % 1) * 6
  local x = 1 - math.abs(h % 2 - 1)
  if h < 1 then return 255, 255 * x, 0 elseif h < 2 then return 255 * x, 255, 0
  elseif h < 3 then return 0, 255, 255 * x elseif h < 4 then return 0, 255 * x, 255
  elseif h < 5 then return 255 * x, 0, 255 end
  return 255, 0, 255 * x
end

-- drone state from telemetry: 0 ground, 1 armed, 2 failsafe
local function state()
  if (getRSSI() or 0) == 0 then return 0 end
  local fm = getValue("FM")
  if type(fm) ~= "string" or fm == "" then return 0 end
  if fm == "!FS!" then return 2 end
  local t = string.sub(fm, -1)
  if t == "*" or t == "!" or t == "?" or fm == "OK" or fm == "WAIT" then return 0 end
  return 1
end

local function stick(left)
  local mode = getStickMode and getStickMode() or 2
  local hor = (left == (mode <= 2)) and "rud" or "ail"
  local ver = (left == (mode == 2 or mode == 4)) and "thr" or "ele"
  local x, y = (getValue(hor) or 0) / 1024, (getValue(ver) or 0) / 1024
  return math.atan(x, y) / TWO, math.min(1, math.sqrt(x * x + y * y))   -- clockwise from top
end

-- brightness 0-1 of one LED; u: position on the ring clockwise from the top, t: time
local function level(e, i, u, t, ring)
  if e == 1 then return 0
  elseif e == 2 then return 1
  elseif e == 3 then return 0.06 + 0.94 * (0.5 - 0.5 * math.cos(t * 1.6)) ^ 1.6
  elseif e == 4 then return 0.05 + 0.95 * (0.5 + 0.5 * math.sin(TWO * u - t * 3)) ^ 2
  elseif e == 5 then return math.max(0.03, 1 - ((t * 0.7 - u) % 1) * 1.7) ^ 2
  elseif e == 6 then
    local d = math.abs((u - ring.a + 0.5) % 1 - 0.5) * 10
    return 0.07 + 0.93 * ring.m * math.exp(-0.35 * d * d)
  elseif e == 7 then
    if not ring.fill then return 0.05 + 0.2 * (0.5 - 0.5 * math.cos(t * 1.6)) end
    return math.max(0.04, math.min(1, ring.fill * 10 - math.floor(((u + 0.5) % 1) * 10 + 0.01)))
  end
  return 0.04 + 0.96 * math.max(0, math.sin(t * (1 + (i * 7 % 10) * 0.13) + i * 2.4)) ^ 4
end

-- calculates all LEDs into r, g, b (index 0-25)
local function frame(now, c, flight, warn)
  local e, col = c[flight and 3 or 1], c[flight and 4 or 2]
  local t = now / 100 * (0.25 + 0.25 * c[6])
  local bri = ({ 0.08, 0.2, 0.42, 0.7, 1 })[c[5]]
  local bat = getShmVar(SHM_BAT) or 0
  for side = 0, 1 do
    local left = side == 1
    local ring = {}
    if e == 6 then ring.a, ring.m = stick(left)
    elseif e == 7 and (getRSSI() or 0) > 0 then
      if left then ring.fill = bat % 1000 > 0 and (bat % 1000 - 1) / 100 or nil
      else ring.fill = (getValue("RQly") or 0) / 100 end
    end
    local pick = COLORS[col]
    if e == 7 and ring.fill and ring.fill < 0.25 then pick = COLORS[6] end
    for i = 0, 9 do
      local n = side * 10 + i
      local u = (i / 10 + (left and 0.25 or 0.75)) % 1
      -- moving effects run mirrored on the left ring
      local k = level(e, n, (left and (e == 4 or e == 5)) and (1 - u) % 1 or u, t, ring) * bri
      if warn == 2 then
        k = math.floor(now / 15) % 2 == 0 and 1 or 0
        r[n], g[n], b[n] = 255 * k, 0, 0
      elseif warn == 1 then
        k = 0.1 + 0.6 * (0.5 - 0.5 * math.cos(now / 100 * 6))
        r[n], g[n], b[n] = 255 * k, 170 * k, 0
      elseif pick then r[n], g[n], b[n] = pick[1] * k, pick[2] * k, pick[3] * k
      else
        local x, y, z = hue(u + t * 0.15)
        r[n], g[n], b[n] = x * k, y * k, z * k
      end
    end
  end
  local s, k = COLORS[col] or COLORS[1], e == 1 and 0 or 0.25 * bri
  for n = 20, 25 do r[n], g[n], b[n] = s[1] * k, s[2] * k, s[3] * k end
end

local function run()
  local now = getTime()
  if now - last < 4 and now >= last then return end
  last = now
  local c = decode(load())
  local s = state()
  local warn = 0
  if c[7] == 1 then
    local bat = math.floor((getShmVar(SHM_BAT) or 0) / 1000)
    if s == 2 then warn = 2
    elseif s == 1 then warn = bat end
  end
  local view = getShmVar(SHM_VIEW) or 0        -- tool shows the flight light on the ground
  frame(now, c, s ~= 0 or (view > 0 and math.abs(now - view) < 50), warn)
  for i = 0, math.min(LED_STRIP_LENGTH, 26) - 1 do
    setRGBLedColor(i, math.floor(r[i]), math.floor(g[i]), math.floor(b[i]))
  end
  applyRGBLedColors()
end

local function init() last, stored = -10, nil end

local function background() end

return { run = run, background = background, init = init,
  load = load, decode = decode, r = r, g = g, b = b }
