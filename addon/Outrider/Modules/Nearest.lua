-- Modules/Nearest.lua  (P3-07)
-- /ride near <kind>: nearest known place of that kind on this continent
-- (world yards), same faction or neutral, sets a waypoint and says how far.
-- When dead, a corpse arrow uses the actual corpse position from
-- C_DeathInfo.GetCorpseMapPosition; the nearest spirit healer is NOT the
-- guaranteed respawn point (Forever graveyards depend on subzones).
-- No corpse coordinates: preserve the previous waypoint and report unknown.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("Nearest", {
  title = "Nearest place (/ride near)",
  phase = "P3",
  order = 52,
  defaults = { spiritOnDeath = false, corpseArrow = true },
})
ns.Nearest = M

function M:OnInitialize()
  local global = ns.db.global
  global.graveyards = ns.KeepTable(global.graveyards, "Nearest:global.graveyards") or {}
  self.graveyards = global.graveyards
end

M.ALIASES = {
  spirit = "spirit_healer", healer = "spirit_healer", flight = "flight_master", fly = "flight_master",
  vendor = "vendor", repair = "repair", trainer = "trainer", mail = "mailbox", mailbox = "mailbox",
  bank = "bank", ah = "auction", auction = "auction", stable = "stable_master",
  inn = "innkeeper", innkeeper = "innkeeper", guild = "guild_master", tabard = "tabard",
  ammo = "ammo", arrows = "ammo", bullets = "ammo", -- a vendor whose goods include ammo (POICapture)
  class = "class_trainer", -- your own class trainer (Map and places, 2026-11-20)
}

function M:OnEnable()
  self:On("PLAYER_DEAD", self.OnDead)
  self:On("PLAYER_ALIVE", self.OnAlive)
  self:On("PLAYER_ALIVE", function(mod)
    if C.Readable(C.Call("UnitIsGhost", "player")) == true then
      mod:ConfirmDeath()
      mod:RecordGhostSpawn()
    end
  end)
  self:On("PLAYER_UNGHOST", self.OnResurrected)
  self:On("PLAYER_UNGHOST", function(mod)
    if mod.deathLog and mod.deathLog.confirmed then mod:FinishDeathLog()
    else mod.deathLog = nil end
    mod.pendingDeath = nil
  end)
  self:On("OTR_WAYPOINT_CLEARED", function(mod, _, w, why)
    if w == mod.corpseWP and why == "arrived" then mod.corpseArrived = true end
  end)
end

-- DEEP-18: learn graveyard destinations from real ghost respawns.
-- Never choose a location based on nearest Euclidean spirit healer:
-- Forever's subzone bindings may choose a farther graveyard.
function M:GraveyardKey(mapID, subzone)
  if type(mapID) ~= "number" or type(subzone) ~= "string" then return nil end
  return tostring(mapID) .. ":" .. subzone:lower()
end

function M:PredictedGraveyard(mapID, subzone)
  local key = self:GraveyardKey(mapID, subzone)
  local observations = key and self.graveyards and self.graveyards[key]
  if type(observations) ~= "table" then return nil end
  local top
  for _, g in pairs(observations) do
    if not top or (g.count or 0) > (top.count or 0) then top = g end
  end
  return top and { mapID = top.mapID, x = top.x, y = top.y, count = top.count,
    confidence = "observed, not guaranteed", subzone = subzone } or nil
end

function M:RecordGhostSpawn()
  if not self.deathLog or not self.deathLog.confirmed or self.deathLog.spawn
    or C.Readable(C.Call("UnitIsGhost", "player")) ~= true then return false end
  local mapID, x, y = C.PlayerPosition("player")
  if not (mapID and type(x) == "number" and type(y) == "number") then return false end
  local log = self.deathLog
  log.spawn = { mapID = mapID, x = x, y = y }
  local key = self:GraveyardKey(log.mapID, log.subzone)
  if key then
    local locations = self.graveyards[key] or {}
    local name = tostring(mapID) .. ":" .. math.floor(x * 100 + 0.5) .. ":" .. math.floor(y * 100 + 0.5)
    local entry = locations[name] or { mapID = mapID, x = x, y = y, count = 0 }
    entry.count = entry.count + 1
    locations[name] = entry
    self.graveyards[key] = locations
  end
  local p = log.predicted
  log.correct = p and p.mapID == mapID and math.abs(p.x - x) < 0.02 and math.abs(p.y - y) < 0.02 or nil
  self:Info("graveyard observed: death %s map %s -> ghost map %d %.1f,%.1f; prior prediction %s",
    tostring(log.subzone), tostring(log.mapID), mapID, x * 100, y * 100,
    log.predicted and (log.correct and "matched" or "different") or "unavailable")
  return true
end

function M:FinishDeathLog()
  if self.deathLog then
    ns.db.global.deathHistory = ns.db.global.deathHistory or {}
    local history = ns.db.global.deathHistory
    history[#history + 1] = self.deathLog
    while #history > 100 and ns.Archive:Shift("deaths", history, { path = "global.deathHistory" }) do end
  end
  self.deathLog = nil
end

function M:OnDisable()
  self.pendingDeath = nil
  if self.pendingDeathTimer then self.pendingDeathTimer:Cancel() self.pendingDeathTimer = nil end
  self:StopCorpsePolling()
  self.dead = nil
end

function M:StopCorpsePolling()
  if self.corpseTicker then self.corpseTicker:Cancel() self.corpseTicker = nil end
end

-- Modern Forever API. The old global GetCorpseMapPosition was removed.
-- Readable vector2 is required; never run numeric operations on secret values.
function M:CorpsePosition()
  local mapID = C.PlayerPosition("player")
  if not mapID then return nil end
  local pos = C.Call("C_DeathInfo.GetCorpseMapPosition", mapID)
  if not pos then return nil end
  local x, y
  if type(pos) == "table" and type(pos.GetXY) == "function" then
    local ok, a, b = pcall(pos.GetXY, pos)
    if ok then x, y = a, b end
  elseif type(pos) == "table" then
    x, y = pos.x, pos.y
  end
  x, y = tonumber(C.Readable(x)), tonumber(C.Readable(y))
  if not (x and y and x > 0 and x < 1 and y > 0 and y < 1) then return nil end
  return mapID, x, y
end

function M:TryCorpse()
  if not self.dead or self.corpseWP or not self:Settings().corpseArrow then return false end
  local mapID, x, y = self:CorpsePosition()
  if not mapID then return false end
  local W = ns.Waypoints
  if not W then return false end
  local ok, wp = W:Set(mapID, x, y, "Your corpse")
  if not ok then return false end
  self.corpseWP = wp
  self:StopCorpsePolling()
  self:Info("corpse arrow on map %d at %.1f, %.1f", mapID, x * 100, y * 100)
  return true
end

function M:PollCorpse()
  if self:TryCorpse() then return end
  self.corpseAttempts = (self.corpseAttempts or 0) + 1
  if self.corpseAttempts >= 15 then
    self:StopCorpsePolling()
    self:Info("corpse location unavailable; old waypoint was left unchanged")
  end
end

function M:OnAlive()
  if C.Readable(C.Call("UnitIsGhost", "player")) == true then
    self:ConfirmDeath()
  end
  if not self.dead and C.Readable(C.Call("UnitIsGhost", "player")) ~= true then return end
  self.dead = true
  if self:TryCorpse() then return end
  if not self.corpseTicker then
    self.corpseAttempts = 0
    self.corpseTicker = ns.Timer.Ticker(2, function() M:PollCorpse() end, "nearest:corpse")
  end
end

function M:OnResurrected()
  self.pendingDeath = nil
  if self.pendingDeathTimer then self.pendingDeathTimer:Cancel() self.pendingDeathTimer = nil end
  self:StopCorpsePolling()
  local W = ns.Waypoints
  -- Only touch our own corpse waypoint. If the player changed it, leave it.
  local ownCorpse = self.corpseWP and W and W.current == self.corpseWP
  local arrivedCorpse = self.corpseArrived and W and W.current == nil
  if ownCorpse or arrivedCorpse then
    if ownCorpse then W:Clear("resurrected") end
    local previous = self.savedWaypoint
    if previous then W:Set(previous.mapID, previous.x, previous.y, previous.title, previous.opts) end
  end
  self.corpseWP, self.corpseArrived, self.savedWaypoint, self.dead, self.corpseAttempts = nil, nil, nil, nil, nil
end

-- What a trainer's title looks like for each kind of training, as the game
-- writes it: Classic titles name the rank ("Journeyman Leatherworker", "Expert
-- Alchemist"), Forever and the guides use "Leatherworking Trainer" (2026-11-21:
-- a leatherworking arrow found nothing because only "leatherworking trainer"
-- was looked for).
M.TRAINER_TITLES = {
  -- (Weaponsmith, Armorsmith and Weapon/Armor Crafter teach only the specialization, not the ranks: left out)
  alchemy = { "alchemist", "alchemy trainer" }, blacksmithing = { "blacksmith" },
  enchanting = { "enchanter", "enchanting trainer" },
  engineering = { "engineer" }, leatherworking = { "leatherworker", "leatherworking trainer", "leathercraft" }, tailoring = { "tailor" },
  herbalism = { "herbalis" }, mining = { "mining trainer", "miner" }, skinning = { "skinning trainer", "skinner" },
  -- Forever's Zephras Isle titles its first aid trainers "<Medic>" (NPC pack, 2026-11-26)
  cooking = { "cooking trainer", "chef", "cook" }, ["first aid"] = { "first aid trainer", "physician", "surgeon", "medic" },
  fishing = { "fishing trainer", "fisher", "angler" }, -- Forever: "<Fisher>", "<Fisherman>"
  riding = { "riding trainer", "riding instructor" },
  ["weapon master"] = { "weapon master" }, ["pet trainer"] = { "pet trainer" },
}
-- The kind of training a (lower-case) title names, or nil ("junior herbalism trainer" -> "herbalism").
function M.TitleProfession(title)
  if type(title) ~= "string" or title == "" then return nil end
  local best, bestLen
  for what, words in pairs(M.TRAINER_TITLES) do
    for _, w in ipairs(words) do
      -- the longest match wins ("pet trainer" over nothing, "first aid trainer" over "trainer")
      if title:find(w, 1, true) and (not bestLen or #w > bestLen) then best, bestLen = what, #w end
    end
  end
  return best
end
M.CLASSES = { warrior = true, paladin = true, hunter = true, rogue = true, priest = true, shaman = true, mage = true,
  warlock = true, druid = true }
-- A saved "teaches <class>" that its title contradicts (bug 2026-12-02: profession
-- trainers that teach only a rank were saved as the player's class). Read-only:
-- the saved record is left as it is; the next visit corrects it.
function M.RecordContradicted(taught, title)
  if not M.CLASSES[tostring(taught)] then return false end
  local t = tostring(title or ""):lower()
  return M.TitleProfession(t) ~= nil and not M.TitleNamesClass(t, taught)
end
-- the highest rank a trainer teaches, from its title or a guide note
-- (1 Apprentice 75, 2 Journeyman 150, 3 Expert 225, 4 Artisan 300); nil = not stated
function M.TrainerRank(title, note)
  local t = (tostring(title or "") .. " " .. tostring(note or "")):lower()
  if t:find("artisan", 1, true) then return 4 end
  if t:find("expert", 1, true) then return 3 end
  if t:find("journeyman", 1, true) then return 2 end
  if t:find("apprentice", 1, true) then return 1 end
end
-- the rank you need next for a skill cap (75 -> 2 Journeyman ...)
function M.RankFor(max)
  max = tonumber(max) or 0
  if max < 75 then return 1 elseif max < 150 then return 2 elseif max < 225 then return 3 else return 4 end
end
function M.NextRank(max)
  max = tonumber(max) or 0
  if max >= 300 then return nil end
  if max >= 225 then return 4 elseif max >= 150 then return 3 elseif max >= 75 then return 2 end
  return 1
end

-- Does a (lower-case) trainer title name this class as a whole word?
function M.TitleNamesClass(title, cls)
  if type(title) ~= "string" or type(cls) ~= "string" or cls == "" then return false end
  local padded = " " .. title:gsub("[^%a]", " ") .. " "
  return padded:find(" " .. cls .. " ", 1, true) ~= nil
end

-- Does this place fit what was asked for? kind is a place kind, or
-- "class_trainer", or "trainer:<what>[:<rank>]".
function M.Fits(p, kind, ctx)
  if kind == "ammo" then
    for _, g in ipairs(p.goods or {}) do if g == "ammo" then return true end end
    return false
  end
  if p.kind ~= ctx.want then return false end
  -- seen teaching at its trainer window: that's the truth, whatever the title says
  local taught = p.npcID and type(ns.db.global.teaches) == "table" and ns.db.global.teaches[p.npcID]
  if taught and M.RecordContradicted(taught, p.title) then taught = nil end
  if taught and (ctx.cls or ctx.what) then
    if ctx.cls then return taught == ctx.cls end
    if taught ~= ctx.what then return false end
    local r = ctx.rank and M.TrainerRank(p.title, p.note)
    return not (r and r < ctx.rank)
  end
  local title = tostring(p.title or ""):lower()
  if ctx.cls then
    -- the class named in a trainer's title: "Priest Trainer", and the old
    -- capital titles "High Priest", "Master Mage", "Grand Master Rogue"
    if not M.TitleNamesClass(title, ctx.cls) then return false end
    -- a starter trainer that only teaches to level 6 (Zephras Isle) is no use later
    local cap = tonumber(tostring(p.note or ""):match("up to level (%d+)"))
    if cap and ctx.level > cap then return false end
    return true
  end
  if ctx.what then
    local words = M.TRAINER_TITLES[ctx.what] or { ctx.what .. " trainer" }
    local ok = false
    for _, w in ipairs(words) do if title:find(w, 1, true) then ok = true break end end
    if not ok then return false end
    -- a trainer known to stop below the rank you need can't help
    local r = ctx.rank and M.TrainerRank(p.title, p.note)
    if r and r < ctx.rank then return false end
    return true
  end
  return true
end

-- Returns poi, yards (or nil, reason).
function M:Find(kind)
  local W = ns.Waypoints
  local mapID = C.PlayerPosition("player")
  local _, px, py = W.PlayerWorldPos()
  if not (mapID and px) then return nil, "your position is unknown here" end
  local here = W.WorldPos(mapID, 0.5, 0.5)
  local faction = C.Call("UnitFactionGroup", "player")
  local ctx = { level = tonumber(C.Call("UnitLevel", "player")) or 1 }
  local what, rank = kind:match("^trainer:([^:]+):?(%d*)$")
  ctx.want = (kind == "class_trainer" or what) and "trainer" or kind
  ctx.cls = kind == "class_trainer" and tostring(C.Readable(C.Call("UnitClass", "player")) or ""):lower() or nil
  ctx.what, ctx.rank = what, tonumber(rank)
  -- trust: places you recorded, then the NPC pack, then the leveling guides.
  -- Measured 2026-11-21 against 238 NPCs Gary stood next to (docs/POI_AUDIT.md):
  -- the pack was wrong 1% of the time, the guides 7%. The guides fill gaps
  -- (Forever's new and redrawn zones) where the pack has no such NPC.
  -- one NPC can be several places (Nyalah Brightfire, Cook: vendor and
  -- trainer): a place you recorded hides the pack's row of the same kind only
  -- (bug 2026-11-27: her recorded vendor spot hid her as a cooking trainer)
  local candidates, named = {}, {}
  local function key(name, k) return tostring(name) .. "|" .. tostring(k) end
  for _, p in pairs(ns.db.global.pois or {}) do
    candidates[#candidates + 1] = p
    if p.name then named[key(p.name, p.kind)] = true end
  end
  if ns.NPCPack then
    for _, p in ipairs(ns.NPCPack:OfKind(ctx.want)) do
      if not named[key(p.name, ctx.want)] then
        candidates[#candidates + 1] = { kind = ctx.want, mapID = p.mapID, x = p.x, y = p.y, name = p.name, title = p.title, faction = p.faction, npcID = p.npcID }
        named[key(p.name, ctx.want)] = true
      end
    end
  end
  for _, g in ipairs(ns.Data:All("place")) do
    local gm = g.kind == ctx.want and not named[key(g.name, ctx.want)] and ns.Travel and ns.Travel:MapByName(g.zone)
    if gm then
      candidates[#candidates + 1] = { kind = ctx.want, mapID = gm, x = g.x, y = g.y, name = g.name, title = g.title,
        faction = g.faction, note = g.note, guide = true }
      named[key(g.name, ctx.want)] = true
    end
  end
  -- trainers on this very map that don't fit, and why: the log then explains a
  -- far-away answer (bug 2026-12-02: a herbalist in town, the arrow to Stormwind)
  if ctx.want == "trainer" and (ctx.what or ctx.cls) then
    local why = {}
    for _, p in ipairs(candidates) do
      if p.kind == "trainer" and p.mapID == mapID and #why < 6 then
        local reason
        local named = ctx.what and M.TitleProfession(tostring(p.title or ""):lower()) == ctx.what
        local taught = p.npcID and type(ns.db.global.teaches) == "table" and ns.db.global.teaches[p.npcID]
        if not M.Fits(p, kind, ctx) then
          local r = ctx.rank and M.TrainerRank(p.title, p.note)
          if taught and (named or taught == ctx.what) and not M.RecordContradicted(taught, p.title) then
            reason = "recorded as teaching " .. tostring(taught)
          elseif named and r and r < ctx.rank then reason = "teaches only to rank " .. r end
        elseif named and p.faction and p.faction ~= faction then reason = "other faction" end
        if reason then why[#why + 1] = string.format("%s (%s)", tostring(p.name), reason) end
      end
    end
    if #why > 0 then self:Info("near %s: skipped here: %s", kind, table.concat(why, "; ")) end
  end
  local best, bestD
  local away = {} -- fits, but on another continent (an island start, say)
  for _, p in ipairs(candidates) do
    if M.Fits(p, kind, ctx) and (p.faction == nil or p.faction == faction) then
      local cont, wx, wy = W.WorldPos(p.mapID, p.x, p.y)
      if wx and cont == here then
        local d = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2)
        if not bestD or d < bestD then best, bestD = p, d end
      elseif wx then
        away[#away + 1] = p
      end
    end
  end
  if best then return best, bestD end
  local label = ctx.cls and (ctx.cls .. " trainer") or what and (what .. (what:find("trainer") or what:find("master") and "" or " trainer")) or kind:gsub("_", " ")
  if #away == 0 then return nil, "no " .. label .. " known for your faction yet" end
  -- none here: the one quickest to reach by the boats, flights and portals Outrider knows
  local T = ns.Travel
  local prep = T and T.enabled and T:Prepare()
  local quick, quickT
  for _, p in ipairs(away) do
    local t = prep and T:TimeTo(prep, T.Point(p.mapID, p.x, p.y, p.name))
    if t and (not quickT or t < quickT) then quick, quickT = p, t end
  end
  if quick then return quick, nil, { seconds = quickT, label = label } end
  -- no known way there yet: name a few, never "none"
  table.sort(away, function(a, b) return tostring(a.name) < tostring(b.name) end)
  local names = {}
  for i = 1, math.min(3, #away) do
    local z = T and T.ZoneName and T.ZoneName(away[i].mapID) or ("map " .. tostring(away[i].mapID))
    names[#names + 1] = string.format("%s (%s)", tostring(away[i].name), tostring(z))
  end
  return nil, string.format("no %s here; known elsewhere: %s. Outrider doesn't know the way off this area yet (it learns boats and portals as you use them)",
    label, table.concat(names, ", "))
end

function M:Go(kind)
  local p, d, away = self:Find(kind)
  if not p then return false, d end
  ns.Waypoints:Set(p.mapID, p.x, p.y, p.name or kind)
  if away then
    local zone = ns.Travel and ns.Travel.ZoneName and ns.Travel.ZoneName(p.mapID) or "another zone"
    self:Info("nearest %s: %s in %s, about %s away (another continent)", kind, tostring(p.name), tostring(zone), ns.Travel.Minutes(away.seconds))
    return true, string.format("No %s here. Nearest: %s in %s, about %s away. Waypoint set (open Travel for the way).",
      away.label, p.name or kind, tostring(zone), ns.Travel.Minutes(away.seconds))
  end
  self:Info("nearest %s: %s %.0f yards", kind, tostring(p.name), d)
  return true, string.format("%s, %d yards. Waypoint set.", p.name or kind, math.floor(d + 0.5))
end

-- NEW-11: record a death only after a real ghost or dead state.
-- Feign Death may emit death-like events while still alive. A false event
-- must never contaminate graveyard learning, death history, or corpse routing.
function M:ActualDeath()
  -- Feign Death's spell ID is 5384. Treat positive detection as a veto,
  -- even if a client reports UnitIsDead during the feign animation.
  if C.Readable(C.Call("UnitIsFeignDeath", "player")) == true then return false end
  local feign = C.Call("C_UnitAuras.GetPlayerAuraBySpellID", 5384)
  if type(feign) == "table" then return false end -- queried specifically for Feign Death (5384)
  local ghost = C.Readable(C.Call("UnitIsGhost", "player"))
  if ghost == true then return true end
  local dead = C.Readable(C.Call("UnitIsDeadOrGhost", "player"))
  if dead == true then return true end
  dead = C.Readable(C.Call("UnitIsDead", "player"))
  return dead == true
end

function M:ConfirmDeath()
  if not self:ActualDeath() then return false end
  if self.deathLog and self.deathLog.confirmed then return true end
  local context = self.pendingDeath or {}
  self.pendingDeath = nil
  if self.pendingDeathTimer then self.pendingDeathTimer:Cancel() self.pendingDeathTimer = nil end
  self:StopCorpsePolling()
  self.dead, self.corpseWP, self.corpseArrived, self.corpseAttempts = true, nil, nil, 0
  local mapID = context.mapID or C.PlayerPosition("player")
  local subzone = context.subzone or C.Readable(C.Call("GetSubZoneText"))
  self.deathLog = { t = context.t or time(), mapID = mapID, subzone = subzone,
    predicted = self:PredictedGraveyard(mapID, subzone), confirmed = true }
  local W = ns.Waypoints
  local w = W and W.current
  self.savedWaypoint = w and { mapID = w.mapID, x = w.x, y = w.y, title = w.title, opts = w.opts } or nil
  self:TryCorpse()
  return true
end

function M:OnDead()
  if self:ConfirmDeath() then return end
  -- A death event can arrive before the client updates UnitIsDead*. Retain
  -- only its origin briefly; do not record until a later state confirms it.
  self.pendingDeath = { t = time(), mapID = C.PlayerPosition("player"),
    subzone = C.Readable(C.Call("GetSubZoneText")) }
  if self.pendingDeathTimer then self.pendingDeathTimer:Cancel() end
  self.pendingDeathTimer = ns.Timer.After(0.3, function()
    M.pendingDeathTimer = nil
    if not M.enabled or not M.pendingDeath then return end
    if not M:ConfirmDeath() then
      M.pendingDeath = nil
      M:Info("ignored death-like event: player not dead or a ghost (possible Feign Death)")
    end
  end, "nearest:confirm-death")
end

function M:Activity()
  return "/ride near spirit|flight|vendor|repair|trainer|mail|bank|ah|stable|inn|guild"
end

ns.AddCommand("near", "<spirit|flight|vendor|repair|trainer|mail|bank|ah|stable|inn|guild|ammo>  waypoint to the nearest one", function(arg)
  -- "/ride near trainer fishing": a trainer for that profession or role
  local what = (arg or ""):lower():match("^trainer%s+(.+)$")
  if what then local _, msg = M:Go("trainer:" .. what) ns.Print(msg) return end
  local kind = M.ALIASES[(arg or ""):lower()]
  if not kind then ns.Print("usage: /ride near spirit|flight|vendor|repair|trainer|mail|bank|ah|stable|inn|guild|ammo") return end
  local _, msg = M:Go(kind)
  ns.Print(msg)
end)

ns.AddCommand("grave", "grave  observed subzone-specific graveyard prediction", function()
  local mapID = C.PlayerPosition("player")
  local subzone = C.Readable(C.Call("GetSubZoneText"))
  local g = M:PredictedGraveyard(mapID, subzone)
  if not g then
    ns.Print("graveyard for %s: no verified ghost-spawn observations yet; nearest healer is not a prediction",
      tostring(subzone or "unknown subzone"))
  else
    ns.Print("observed ghost spawn for %s: map %d at %.1f %.1f (%d observations; not guaranteed)",
      subzone, g.mapID, g.x * 100, g.y * 100, g.count)
  end
end)
