-- Modules/SimCore.lua
-- The engine behind the practice sim (Gary, 2026-12-04: "it should also have a
-- damage/heal/tank sim like this", a web sim with dummies you hit with your
-- keys). Pure: no frames, no game calls, nothing cast in the game. The Sim
-- page (Modules/Sim.lua) feeds it your spells' tooltip numbers and stats and
-- draws it; you press its buttons (or 1-= while the page has the keyboard).
--
-- Three modes:
--   damage  1 or 5 training dummies that never hit back; you are hit capped.
--   tank    the dummies hit you; armor, dodge and parry take their share.
--   heal    a party of five takes scripted damage; you keep them up.
-- Spells: { name, avg, dot, heal, cast, cd, cost, aoe, melee, icon }
--   avg   the tooltip amount (a damage or heal total; dot/hot over `dot` sec)
--   cost  power per cast (mana, rage or energy: player.powerType)
-- The sim's own choices (dummy hits, party damage) are test settings, not
-- game data; the page says so.

local _, ns = ...
local S = {}
ns.SimCore = S

S.GCD = 1.5
S.TICK = 3            -- dot and hot ticks every 3 seconds
S.SPELL_CRIT = 1.5    -- a spell crit does x1.5 (Classic)
S.MELEE_CRIT = 2.0
S.DUMMY_HP = 30000
S.DUMMY_SWING = 2.0   -- tank mode: each dummy swings every 2 s
S.DUMMY_HIT = 0.05    -- ... for 5% of your health before armor
S.ARMOR_CAP = 0.75
S.ENERGY_REGEN = 10   -- a second
S.RAGE_PER_DAMAGE = 0.05
S.PARTY = { "Tank", "You", "Rogue", "Mage", "Hunter" }

-- A small repeatable random source (the same run gives the same crits).
function S.Rng(seed)
  local x = (tonumber(seed) or 12345) % 2147483647
  if x <= 0 then x = x + 2147483646 end
  return function()
    x = (x * 16807) % 2147483647
    return (x - 1) / 2147483646
  end
end

-- Armor's share of a physical hit (Classic sum).
function S.ArmorCut(armor, level)
  armor, level = tonumber(armor) or 0, tonumber(level) or 1
  if armor <= 0 then return 0 end
  local r = armor / (armor + 400 + 85 * level)
  return math.min(S.ARMOR_CAP, r)
end

-- Spells whose tooltip says they hit several enemies.
function S.IsAoe(text)
  local low = tostring(text or ""):lower()
  return (low:find("all enemies", 1, true) or low:find("nearby enemies", 1, true)
    or low:find("enemies within", 1, true) or low:find("enemies in", 1, true)
    or low:find("each enemy", 1, true) or low:find("up to %d+ enemies") or low:find("all targets", 1, true)) and true or false
end

local function copy(t)
  local o = {}
  for k, v in pairs(t or {}) do o[k] = v end
  return o
end

-- opts = { mode, dummies, infinite, length, seed, spells, player = { hp, mana,
--   powerType ("mana"|"rage"|"energy"), level, crit (0-1), armor, dodge,
--   parry (0-100), regen (mana a second), auto = { min, max, speed, melee } } }
function S.New(opts)
  opts = opts or {}
  local p = copy(opts.player)
  p.maxHp = tonumber(p.hp) or 1000
  p.hp, p.max = p.maxHp, p.maxHp
  p.powerType = p.powerType or "mana"
  p.maxPower = tonumber(p.maxPower or p.mana) or 1000
  if p.powerType == "rage" then p.maxPower = 100 end
  if p.powerType == "energy" then p.maxPower = 100 end
  p.power = p.powerType == "rage" and 0 or p.maxPower
  local st = {
    mode = opts.mode or "damage", infinite = opts.infinite and true or false,
    length = tonumber(opts.length) or 60, t = 0, running = false, done = false,
    rng = S.Rng(opts.seed), player = p, spells = {},
    cds = {}, gcd = 0, casting = nil, dots = {}, target = 1,
    total = 0, healed = 0, overheal = 0, taken = 0, avoided = 0, deaths = 0,
    bySpell = {}, swing = 0, events = {}, lastSwing = {},
  }
  for i, s in ipairs(opts.spells or {}) do st.spells[i] = copy(s) end
  local n = math.max(1, math.min(5, tonumber(opts.dummies) or 1))
  st.units = {}
  if st.mode == "heal" then
    for i, name in ipairs(S.PARTY) do
      local max = name == "Tank" and math.floor(p.maxHp * 1.6) or p.maxHp
      st.units[i] = { name = name, hp = max, max = max, you = name == "You" }
    end
    st.target = 1
  else
    for i = 1, n do
      st.units[i] = { name = n == 1 and "Training Dummy" or ("Dummy " .. i), hp = S.DUMMY_HP, max = S.DUMMY_HP, enemy = true }
      st.lastSwing[i] = (i - 1) * 0.4 -- staggered
    end
  end
  return st
end

function S.Start(st)
  if st.done then return false end
  st.running = true
  return true
end

local function alive(u) return u and u.hp > 0 end

function S.LiveEnemies(st)
  local out = {}
  for _, u in ipairs(st.units) do if u.enemy and alive(u) then out[#out + 1] = u end end
  return out
end

-- Tab: the next living unit.
function S.NextTarget(st)
  local n = #st.units
  for step = 1, n do
    local i = (st.target - 1 + step) % n + 1
    if alive(st.units[i]) then st.target = i return i end
  end
  return st.target
end

function S.SetTarget(st, i)
  if st.units[i] then st.target = i end
end

local function note(st, spell, amount, crit, kind)
  local e = st.bySpell[spell] or { amount = 0, casts = 0, crits = 0, hits = 0, kind = kind }
  st.bySpell[spell] = e
  e.amount = e.amount + amount
  e.hits = e.hits + 1
  if crit then e.crits = e.crits + 1 end
end

local function gainRage(st, dealt)
  local p = st.player
  if p.powerType == "rage" then p.power = math.min(p.maxPower, p.power + dealt * S.RAGE_PER_DAMAGE) end
end

-- One hit or heal of `amount` from spell `s` on unit u (crit rolled).
local function land(st, s, u, amount, tick)
  if not (u and amount and amount > 0) then return 0 end
  local crit = not tick and st.rng() < (st.player.crit or 0)
  if crit then amount = amount * (s.melee and S.MELEE_CRIT or S.SPELL_CRIT) end
  amount = math.floor(amount + 0.5)
  if s.heal then
    if not alive(u) then return 0 end
    local room = u.max - u.hp
    local used = math.min(room, amount)
    u.hp = u.hp + used
    st.healed = st.healed + used
    st.overheal = st.overheal + (amount - used)
    note(st, s.name, used, crit, "heal")
  else
    if not alive(u) then return 0 end
    u.hp = math.max(0, u.hp - amount)
    st.total = st.total + amount
    gainRage(st, amount)
    note(st, s.name, amount, crit, "damage")
  end
  return amount
end

-- Who a spell lands on: a heal on your party target (or you outside heal
-- mode), damage on the target dummy (all of them for an area spell).
local function targets(st, s)
  if s.heal then
    if st.mode == "heal" then return { st.units[st.target] } end
    return { st.player }
  end
  if st.mode == "heal" then return {} end
  if s.aoe then return S.LiveEnemies(st) end
  local u = st.units[st.target]
  if not alive(u) then S.NextTarget(st) u = st.units[st.target] end
  return alive(u) and { u } or {}
end

local function resolve(st, s)
  for _, u in ipairs(targets(st, s)) do
    if s.dot and s.dot > 0 then
      local ticks = math.max(1, math.floor(s.dot / S.TICK + 0.5))
      st.dots[#st.dots + 1] = { s = s, u = u, per = s.avg / ticks, left = ticks, next = st.t + S.TICK }
    else
      land(st, s, u, s.avg)
    end
  end
end

-- Press a slot: true, or false and why ("gcd", "cooldown", "power",
-- "casting", "target", "stopped").
function S.Press(st, slot)
  local s = st.spells[slot]
  if not s then return false, "empty" end
  if st.done then return false, "stopped" end
  if not st.running then S.Start(st) end
  if st.casting then return false, "casting" end
  if st.t < st.gcd then return false, "gcd" end
  if st.t < (st.cds[s.name] or 0) then return false, "cooldown" end
  local p = st.player
  local cost = tonumber(s.cost) or 0
  if not st.infinite and cost > p.power then return false, "power" end
  if not s.heal and st.mode == "heal" then return false, "target" end
  if not s.heal and #S.LiveEnemies(st) == 0 then return false, "target" end
  if not st.infinite then p.power = p.power - cost end
  local e = st.bySpell[s.name] or { amount = 0, casts = 0, crits = 0, hits = 0, kind = s.heal and "heal" or "damage" }
  st.bySpell[s.name] = e
  e.casts = e.casts + 1
  st.gcd = st.t + (s.offGcd and 0 or S.GCD)
  if (s.cd or 0) > 0 then st.cds[s.name] = st.t + s.cd end
  if (s.cast or 0) > 0 then
    st.casting = { s = s, ends = st.t + s.cast, target = st.target }
  else
    resolve(st, s)
  end
  return true
end

-- Seconds left on a slot's cooldown (the longer of the GCD and its own).
function S.Wait(st, slot)
  local s = st.spells[slot]
  if not s then return 0 end
  return math.max(0, (st.cds[s.name] or 0) - st.t, st.gcd - st.t)
end

local function dummySwings(st, upTo)
  local p = st.player
  for i, u in ipairs(st.units) do
    if u.enemy and alive(u) then
      while st.lastSwing[i] + S.DUMMY_SWING <= upTo and p.hp > 0 do
        st.lastSwing[i] = st.lastSwing[i] + S.DUMMY_SWING
        local roll = st.rng() * 100
        local dodge, parry = tonumber(p.dodge) or 0, tonumber(p.parry) or 0
        if roll < dodge + parry then
          st.avoided = st.avoided + 1
        else
          local hit = math.floor(p.maxHp * S.DUMMY_HIT * (1 - S.ArmorCut(p.armor, p.level)) + 0.5)
          p.hp = math.max(0, p.hp - hit)
          st.taken = st.taken + hit
        end
      end
    end
  end
end

-- Heal mode: the tank takes a steady beating, someone takes a spike every
-- few seconds, everyone takes a pulse every 15 s.
local function partyDamage(st, from, to)
  local function hurt(u, frac)
    if not alive(u) then return end
    local d = math.floor(u.max * frac + 0.5)
    u.hp = math.max(0, u.hp - d)
    st.taken = st.taken + d
    if u.hp == 0 then st.deaths = st.deaths + 1 end
  end
  local function crossed(every, offset)
    return math.floor((to - offset) / every) > math.floor((from - offset) / every) and to >= offset
  end
  if crossed(1.5, 0) then hurt(st.units[1], 0.045 + st.rng() * 0.03) end
  if crossed(4, 2) then hurt(st.units[2 + math.floor(st.rng() * 4)], 0.18 + st.rng() * 0.12) end
  if crossed(15, 10) then for _, u in ipairs(st.units) do hurt(u, 0.15) end end
  local you = st.units[2]
  st.player.hp = you and you.hp or st.player.hp
end

local function autoAttack(st, upTo)
  local a = st.player.auto
  if not (a and a.speed and a.speed > 0 and a.min) or st.mode == "heal" then return end
  while st.swing <= upTo do
    local u = st.units[st.target]
    if not alive(u) then S.NextTarget(st) u = st.units[st.target] end
    if not alive(u) then break end
    local amount = a.min + (a.max - a.min) * st.rng()
    land(st, { name = "Auto Attack", melee = true }, u, amount)
    st.swing = st.swing + a.speed
  end
end

-- Move the clock on by dt seconds.
function S.Tick(st, dt)
  if not st.running or st.done then return end
  local from = st.t
  local to = math.min(st.length, from + (tonumber(dt) or 0))
  st.t = to
  -- a cast finishing
  local c = st.casting
  if c and c.ends <= to then
    st.casting = nil
    local keep = st.target
    st.target = c.target
    resolve(st, c.s)
    if alive(st.units[keep]) then st.target = keep end
  end
  -- dots and hots
  for i = #st.dots, 1, -1 do
    local d = st.dots[i]
    while d.left > 0 and d.next <= to do
      land(st, d.s, d.u, d.per, true)
      d.left, d.next = d.left - 1, d.next + S.TICK
    end
    if d.left <= 0 or (not d.s.heal and not alive(d.u)) then table.remove(st.dots, i) end
  end
  autoAttack(st, to)
  -- power
  local p = st.player
  if p.powerType == "energy" then p.power = math.min(p.maxPower, p.power + S.ENERGY_REGEN * (to - from))
  elseif p.powerType == "mana" then p.power = math.min(p.maxPower, p.power + (tonumber(p.regen) or 0) * (to - from)) end
  if st.mode == "tank" then dummySwings(st, to) end
  if st.mode == "heal" then partyDamage(st, from, to) end
  -- the end
  if st.mode == "damage" and #S.LiveEnemies(st) == 0 then st.done, st.why = true, "every dummy is down" end
  if st.mode == "tank" and p.hp <= 0 then st.done, st.why = true, "you died" end
  if st.mode == "heal" then
    local up = 0
    for _, u in ipairs(st.units) do if alive(u) then up = up + 1 end end
    if up == 0 then st.done, st.why = true, "the whole party died" end
  end
  if st.t >= st.length then st.done, st.why = true, st.why or "time" end
  if st.done then st.running = false st.casting = nil end
end

-- Quick run: press the first ready slot in bar order each tenth of a second
-- (a test of the bar order inside the sim, not of the game).
function S.AutoRun(st, order)
  S.Start(st)
  local guard = 0
  while not st.done and guard < 20000 do
    guard = guard + 1
    if not st.casting and st.t >= st.gcd then
      for _, slot in ipairs(order or {}) do
        local s = st.spells[slot]
        local skip = s and s.dot and S.Ticking(st, s.name)
        if s and not skip and (not s.heal or st.mode == "heal" or st.player.hp < st.player.maxHp * 0.5) then
          if st.mode == "heal" then S.Lowest(st) end
          if S.Press(st, slot) then break end
        end
      end
    end
    S.Tick(st, 0.1)
  end
  return st
end

-- Heal mode: target whoever is lowest (Quick run only).
function S.Lowest(st)
  local best, bi
  for i, u in ipairs(st.units) do
    if alive(u) and (not best or u.hp / u.max < best) then best, bi = u.hp / u.max, i end
  end
  if bi then st.target = bi end
end

function S.Ticking(st, name)
  local u = st.units[st.target]
  for _, d in ipairs(st.dots) do if d.s.name == name and d.u == u then return true end end
  return false
end

-- { seconds, dps, hps, taken, dtps, overheal, deaths, avoided, rows = { name,
--   amount, casts, crits, share, kind } best first }
function S.Result(st)
  local secs = math.max(1, st.t)
  local r = {
    mode = st.mode, seconds = st.t, why = st.why,
    dps = st.total / secs, hps = st.healed / secs, damage = st.total, healed = st.healed,
    overheal = st.overheal, taken = st.taken, dtps = st.taken / secs,
    deaths = st.deaths, avoided = st.avoided, alive = st.player.hp > 0, rows = {},
  }
  local sum = 0
  for _, e in pairs(st.bySpell) do sum = sum + e.amount end
  for name, e in pairs(st.bySpell) do
    r.rows[#r.rows + 1] = { name = name, amount = e.amount, casts = e.casts, crits = e.crits, hits = e.hits,
      kind = e.kind, share = sum > 0 and e.amount / sum or 0 }
  end
  table.sort(r.rows, function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end return a.name < b.name end)
  return r
end
