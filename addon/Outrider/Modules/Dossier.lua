-- Modules/Dossier.lua
-- A full picture of each character for analysis (Gary, 2026-12-13: "pull a
-- character's information from the game and make it a md file ... level,
-- stats, worn gear, inventory, quests completed, quests accepted, reputation,
-- as much as you can pull"). Read-only: it only reads what the game reports
-- and saves it in ns.db.char.dossier; tools/char-report.ps1 turns the saved
-- file into one Markdown file per character (reports\, kept local).
--
-- Every character, automatically: at login (values the game hasn't loaded yet
-- keep the last good record), then at most once a minute after anything changes (level, gear, bags, quests, reputation,
-- money, pet), never in combat. Not at logout: the game reports empty values
-- then (audit 2026-11-15), so the last good picture stays.
-- What is already saved elsewhere is not copied: the spellbook
-- (char.spellbook), professions and recipes (char.professions), bank and mail
-- counts (global.inventory), quest hand-in times (global.questHistory). The
-- report reads those too.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("Dossier", {
  title = "Character record",
  phase = "P9",
  order = 96,
  defaults = {},
})
ns.Dossier = M

M.SCHEMA = 1
M.DELAY = 60      -- seconds after a change before the next picture
M.SLOTS = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands",
  "Finger 1", "Finger 2", "Trinket 1", "Trinket 2", "Back", "Main hand", "Off hand", "Ranged", "Tabard" }
M.STATS = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }
M.SCHOOLS = { "Physical", "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane" }

-- numbers a call returns, readable ones only (a secret or missing value is nil)
local function nums(name, ...)
  local r = { pcall(C.Call, name, ...) }
  if not r[1] then return nil end
  local out, any = {}, false
  for i = 2, #r do
    local v = C.Readable(r[i])
    if type(v) == "number" then out[i - 1] = v any = true
    elseif type(v) == "string" or type(v) == "boolean" then out[i - 1] = v end
  end
  return any and out or nil
end
local function one(name, ...)
  local t = nums(name, ...)
  return t and t[1]
end
local function str(v)
  v = C.Readable(v)
  return type(v) == "string" and v ~= "" and v or nil
end
local function idOf(link) return tonumber(type(link) == "string" and link:match("item:(%d+)") or nil) end
-- an item the game hasn't loaded yet has no info, but its link carries the name
local function linkName(link) return type(link) == "string" and link:match("|h%[(.-)%]|h") or nil end
local function itemLevel(link, info)
  if info and info.ilvl then return info.ilvl end
  return tonumber(C.Readable(C.Call("C_Item.GetDetailedItemLevelInfo", link)))
end

-- ------------------------------------------------------------------ parts
function M.Identity()
  local name, realm = C.Call("UnitFullName", "player")
  local guild, rank = C.Call("GetGuildInfo", "player")
  local mapID, x, y = C.PlayerPosition("player")
  local map = mapID and C.Call("C_Map.GetMapInfo", mapID)
  local _, class = C.Call("UnitClass", "player")
  local race, raceFile = C.Call("UnitRace", "player")
  return {
    name = str(name), realm = str(realm) or str(C.Call("GetRealmName")),
    class = class, race = str(race), raceFile = str(raceFile), sex = one("UnitSex", "player"),
    faction = str(C.Call("UnitFactionGroup", "player")),
    level = one("UnitLevel", "player"), xp = one("UnitXP", "player"), xpMax = one("UnitXPMax", "player"),
    rested = one("GetXPExhaustion"), money = one("GetMoney"),
    guild = str(guild), guildRank = str(rank),
    zone = str(C.Call("GetRealZoneText")), subzone = str(C.Call("GetSubZoneText")),
    mapID = mapID, mapName = map and str(map.name), x = x, y = y,
    bind = str(C.Call("GetBindLocation")),
    resting = C.Call("IsResting") == true,
  }
end

function M.Stats()
  local s = { primary = {}, resist = {}, spellDamage = {}, spellCrit = {} }
  for i, n in ipairs(M.STATS) do s.primary[n] = nums("UnitStat", "player", i) end -- base, effective, plus, minus
  for i, n in ipairs(M.SCHOOLS) do
    if i > 1 then
      s.resist[n] = nums("UnitResistance", "player", i - 1)                     -- base, total, plus, minus
      s.spellDamage[n] = one("GetSpellBonusDamage", i)
      s.spellCrit[n] = one("GetSpellCritChance", i)
    end
  end
  s.health, s.power = one("UnitHealthMax", "player"), one("UnitPowerMax", "player")
  s.powerType = nums("UnitPowerType", "player")
  s.armor = nums("UnitArmor", "player")                 -- base, effective, armor, plus, minus
  s.attackPower = nums("UnitAttackPower", "player")     -- base, plus, minus
  s.rangedAttackPower = nums("UnitRangedAttackPower", "player")
  s.damage = nums("UnitDamage", "player")               -- min, max, offhand min, max, plus, minus, percent
  s.attackSpeed = nums("UnitAttackSpeed", "player")     -- main hand, off hand
  s.rangedDamage = nums("UnitRangedDamage", "player")   -- speed, min, max, plus, minus, percent
  s.crit, s.rangedCrit = one("GetCritChance"), one("GetRangedCritChance")
  s.dodge, s.parry, s.block = one("GetDodgeChance"), one("GetParryChance"), one("GetBlockChance")
  s.hit, s.spellHit = one("GetHitModifier"), one("GetSpellHitModifier")
  s.healing = one("GetSpellBonusHealing")
  s.manaRegen = nums("GetManaRegen")                    -- out of casting, while casting
  s.defense = nums("UnitDefense", "player")
  return s
end

-- an item's bonuses (+2 Agility, weapon DPS...): only readable numbers
local function statsOf(link)
  local GS = ns.GearScore
  local raw = GS and GS.Stats and GS.Stats(link) or {}
  local out
  for k, v in pairs(raw) do
    v = tonumber(C.Readable(v))
    if v and v ~= 0 then out = out or {} out[k] = v end
  end
  return out
end
M.StatsOf = statsOf

function M.Gear()
  local out = {}
  for slot = 1, 19 do
    local link = C.Call("GetInventoryItemLink", "player", slot)
    if link then
      local info = C.ItemInfo(link) or {}
      local d = nums("GetInventoryItemDurability", slot)
      out[slot] = { slot = M.SLOTS[slot], link = link, id = idOf(link), name = info.name or linkName(link), ilvl = itemLevel(link, info),
        quality = info.quality, type = info.subclass, equip = info.equipLoc,
        dura = d and d[1], duraMax = d and d[2], stats = statsOf(link) }
    end
  end
  return out
end

function M.Bags()
  local out = {}
  for bag = 0, 4 do
    local n = tonumber(C.NumSlots(bag)) or 0
    for slot = 1, n do
      local link = C.ItemLinkAt(bag, slot)
      if link then
        local info = C.ItemInfo(link) or {}
        -- ItemCountAt returns the count and the item ID: one value only, or
        -- tonumber reads the ID as a number base (bug 2026-12-13: no bags read)
        local count = C.ItemCountAt(bag, slot)
        out[#out + 1] = { bag = bag, slot = slot, link = link, id = idOf(link), name = info.name or linkName(link),
          count = tonumber(count) or 1, quality = info.quality, ilvl = itemLevel(link, info),
          type = info.class, subtype = info.subclass, sell = info.sellPrice }
      end
    end
  end
  return out
end

function M.QuestLog()
  local out = {}
  local n = tonumber(C.Call("C_QuestLog.GetNumQuestLogEntries")) or 0
  for i = 1, math.min(n, 100) do
    local q = C.Call("C_QuestLog.GetInfo", i)
    if type(q) == "table" and not q.isHeader and q.questID then
      local objectives = {}
      for _, o in ipairs(C.Call("C_QuestLog.GetQuestObjectives", q.questID) or {}) do
        if type(o) == "table" then
          objectives[#objectives + 1] = { text = str(o.text), done = o.finished == true,
            have = tonumber(C.Readable(o.numFulfilled)), need = tonumber(C.Readable(o.numRequired)), kind = str(o.type) }
        end
      end
      out[#out + 1] = { id = q.questID, title = str(q.title), level = tonumber(C.Readable(q.level)),
        complete = C.Call("C_QuestLog.IsComplete", q.questID) == true,
        failed = q.isFailed == true or nil, objectives = objectives,
        xp = tonumber(C.Readable(C.Call("GetQuestLogRewardXP", q.questID))),
        money = tonumber(C.Readable(C.Call("GetQuestLogRewardMoney", q.questID))) }
    end
  end
  return out
end

-- every quest the server says this character has handed in
function M.Completed()
  local ids = C.Call("C_QuestLog.GetAllCompletedQuestIDs")
  local out = {}
  if type(ids) == "table" and #ids > 0 then
    for _, id in ipairs(ids) do if type(id) == "number" then out[#out + 1] = id end end
  else
    local map = C.Call("GetQuestsCompleted")
    if type(map) == "table" then for id, done in pairs(map) do if done and type(id) == "number" then out[#out + 1] = id end end end
  end
  table.sort(out)
  return out
end

-- titles the game knows for those quests (WoW Forever's own quests aren't in
-- the Questie data the report uses); a title not loaded yet comes next time
function M.QuestNames()
  local out = {}
  local get = C.Resolve("C_QuestLog.GetTitleForQuestID")
  if type(get) ~= "function" then return out end
  for _, id in ipairs(M.Completed()) do
    local ok, t = pcall(get, id)
    t = ok and str(t)
    if t then out[id] = t end
  end
  return out
end

-- reputation as the reputation panel lists it (collapsed headers hide their
-- factions: Outrider does not open them)
function M.Reputation()
  local out = {}
  local modern = C.Resolve("C_Reputation.GetFactionDataByIndex")
  local count = tonumber(C.Call(modern and "C_Reputation.GetNumFactions" or "GetNumFactions")) or 0
  for i = 1, math.min(count, 250) do
    local f
    if modern then
      local d = C.Call("C_Reputation.GetFactionDataByIndex", i)
      if type(d) == "table" then
        f = { name = str(d.name), id = d.factionID, standing = tonumber(C.Readable(d.reaction)),
          value = tonumber(C.Readable(d.currentStanding)), min = tonumber(C.Readable(d.currentReactionThreshold)),
          max = tonumber(C.Readable(d.nextReactionThreshold)), header = d.isHeader == true or nil,
          collapsed = d.isCollapsed == true or nil, atWar = d.atWarWith == true or nil, child = d.isChild == true or nil }
      end
    else
      local r = { pcall(C.Call, "GetFactionInfo", i) }
      if r[1] and r[2] then
        f = { name = str(r[2]), standing = tonumber(r[4]), min = tonumber(r[5]), max = tonumber(r[6]),
          value = tonumber(r[7]), atWar = r[8] == true or nil, header = r[10] == true or nil,
          collapsed = r[11] == true or nil, child = r[14] == true or nil, id = tonumber(r[15]) }
      end
    end
    if f and f.name then out[#out + 1] = f end
  end
  return out
end

function M.Professions()
  local out = {}
  local list = { pcall(C.Call, "GetProfessions") }
  if not list[1] then return out end
  for i = 2, 6 do
    local idx = list[i]
    if idx then
      local r = { pcall(C.Call, "GetProfessionInfo", idx) }
      if r[1] and r[2] then
        out[#out + 1] = { name = str(r[2]), skill = tonumber(C.Readable(r[4])), max = tonumber(C.Readable(r[5])),
          line = tonumber(r[8]), bonus = tonumber(C.Readable(r[9])) }
      end
    end
  end
  return out
end

function M.TalentSummary()
  local T = ns.Talents and ns.Talents.Read and ns.Talents:Read()
  if not (T and T.tabs) then return nil end
  local out = { spent = T.spent, unspent = T.unspent, tabs = {} }
  for i, tab in ipairs(T.tabs) do
    local picked = {}
    for _, t in ipairs(tab.talents or {}) do
      if (t.rank or 0) > 0 then picked[#picked + 1] = { name = t.name, rank = t.rank, max = t.max } end
    end
    out.tabs[i] = { name = tab.name, spent = tab.spent, talents = picked }
  end
  return out
end

function M.Macros()
  local out = {}
  local counts = nums("GetNumMacros")
  if not counts then return out end
  local general, mine = counts[1] or 0, counts[2] or 0
  local function read(i, scope)
    local name, icon, body = C.Call("GetMacroInfo", i)
    if str(name) then out[#out + 1] = { scope = scope, index = i, name = str(name), body = str(body), icon = icon } end
  end
  for i = 1, math.min(general, 120) do read(i, "account") end
  for i = 121, 120 + math.min(mine, 30) do read(i, "character") end
  return out
end

function M.ActionBars()
  local out = {}
  for slot = 1, 120 do
    local kind, id, sub = C.Call("GetActionInfo", slot)
    kind = str(kind)
    if kind then
      local name
      if kind == "spell" then name = C.SpellName(id)
      elseif kind == "macro" then name = str(C.Call("GetMacroInfo", id))
      elseif kind == "item" then local info = C.ItemInfo(id) name = info and info.name end
      out[#out + 1] = { slot = slot, kind = kind, id = tonumber(C.Readable(id)), name = name, sub = str(sub) }
    end
  end
  return out
end

function M.Pet()
  if not C.Call("UnitExists", "pet") then return nil end
  local xp = nums("GetPetExperience")
  local p = {
    name = str(C.Call("UnitName", "pet")), family = str(C.Call("UnitCreatureFamily", "pet")),
    level = one("UnitLevel", "pet"), xp = xp and xp[1], xpMax = xp and xp[2],
    health = one("UnitHealthMax", "pet"), power = one("UnitPowerMax", "pet"),
    armor = nums("UnitArmor", "pet"), attackPower = nums("UnitAttackPower", "pet"),
    damage = nums("UnitDamage", "pet"), stats = {}, abilities = {},
  }
  for i, n in ipairs(M.STATS) do p.stats[n] = nums("UnitStat", "pet", i) end
  for i = 1, 10 do
    local name = C.Call("GetPetActionInfo", i)
    if str(name) then p.abilities[#p.abilities + 1] = str(name) end
  end
  return p
end

function M.Buffs()
  local out = {}
  for i = 1, 40 do
    local a = C.Call("C_UnitAuras.GetAuraDataByIndex", "player", i, "HELPFUL")
    if type(a) ~= "table" then break end
    local name = str(a.name)
    if name then out[#out + 1] = { name = name, id = tonumber(C.Readable(a.spellId)) } end
  end
  return out
end

-- each bag's size and free slots (bag 0 is the backpack)
function M.BagSpace()
  local out = {}
  for bag = 0, 4 do
    local size = tonumber(C.NumSlots(bag)) or 0
    if size > 0 then
      local free = C.Call("C_Container.GetContainerNumFreeSlots", bag)
      if free == nil then free = C.Call("GetContainerNumFreeSlots", bag) end
      local name = C.Call("C_Container.GetBagName", bag)
      if name == nil then name = C.Call("GetBagName", bag) end
      out[#out + 1] = { bag = bag, size = size, free = tonumber(C.Readable(free)), name = str(name) }
    end
  end
  return out
end

-- temporary weapon buffs (poisons, sharpening stones, oils): main and off hand
function M.WeaponBuffs()
  if type(C.Resolve("GetWeaponEnchantInfo")) ~= "function" then return nil end
  local r = nums("GetWeaponEnchantInfo") or {}
  local function hand(has, ms, charges, id)
    if not has or has == 0 then return nil end
    return { minutes = ms and math.floor(ms / 60000) or nil, charges = charges, id = id }
  end
  return { main = hand(r[1], r[2], r[3], r[4]), off = hand(r[5], r[6], r[7], r[8]) }
end

-- names of the items in the bank and mailbox (the Inventory module keeps their
-- counts by ID); an item the game hasn't loaded yet is named next time
function M.ItemNames()
  local inv = ns.db.global.inventory and ns.db.global.inventory[ns.db.key]
  local out = {}
  if type(inv) ~= "table" then return out end
  for _, part in ipairs({ "bank", "mail" }) do
    for id in pairs(type(inv[part]) == "table" and inv[part] or {}) do
      local info = tonumber(id) and C.ItemInfo(tonumber(id))
      if info and info.name then out[tonumber(id)] = info.name end
    end
  end
  return out
end

-- ------------------------------------------------------------------ capture
M.PARTS = { "Identity", "Stats", "Gear", "Bags", "QuestLog", "Completed", "Reputation", "Professions",
  "TalentSummary", "Macros", "ActionBars", "Pet", "Buffs", "ItemNames", "QuestNames", "BagSpace", "WeaponBuffs" }
M.KEYS = { Identity = "who", Stats = "stats", Gear = "gear", Bags = "bags", QuestLog = "quests", Completed = "completed",
  Reputation = "reputation", Professions = "professions", TalentSummary = "talents", Macros = "macros",
  ActionBars = "actions", Pet = "pet", Buffs = "buffs", ItemNames = "itemNames", QuestNames = "questNames", BagSpace = "bagSpace", WeaponBuffs = "weaponBuffs" }

function M:Capture(why)
  if C.InCombat() then self.pending = why or "combat" return nil end
  local rec = { schema = M.SCHEMA, at = time(), addon = ns.version, build = ns.build, why = why,
    gameBuild = C.Call("GetBuildInfo") }
  local prev = type(ns.db.char.dossier) == "table" and ns.db.char.dossier or {}
  local failed, errors = {}, {}
  for _, part in ipairs(M.PARTS) do
    local ok, data = pcall(M[part])
    local key = M.KEYS[part]
    if ok then rec[key] = data
    else
      failed[#failed + 1] = part
      errors[part] = tostring(data):sub(1, 200)
      rec[key] = prev[key] -- keep the last good one
    end
  end
  rec.errors = #failed > 0 and errors or nil
  -- the zone isn't known yet right at login: keep the last one seen
  if rec.who and not rec.who.zone and prev.who then rec.who.zone, rec.who.subzone = prev.who.zone, prev.who.subzone end
  -- a level read of 0 or a missing gear list means the game wasn't ready: keep the last good parts
  if not (rec.who and rec.who.level and rec.who.level > 0) and prev.who then rec.who = prev.who end
  if (not rec.gear or next(rec.gear) == nil) and prev.gear then rec.gear = prev.gear end
  rec.failed = #failed > 0 and failed or nil
  ns.db.char.dossier = rec
  self.pending = nil
  if ns.Review and ns.Review.AfterRecord then ns.Review:AfterRecord() end
  self:Debug("record taken (%s): %d bag items, %d quests, %d completed, %d factions%s", tostring(why),
    #(rec.bags or {}), #(rec.quests or {}), #(rec.completed or {}), #(rec.reputation or {}),
    #failed > 0 and (", failed: " .. table.concat(failed, ", ")) or "")
  if not self.loggedOnce then
    self.loggedOnce = true
    self:Info("character record saved: level %s, %d items in bags, %d quests in the log, %d completed, %d factions",
      tostring(rec.who and rec.who.level), #(rec.bags or {}), #(rec.quests or {}), #(rec.completed or {}), #(rec.reputation or {}))
  end
  return rec
end

-- At most one picture a minute, and no timer: a change marks the record
-- stale; a stale record is taken at the next change, the end of a fight or
-- when you start moving, once the minute is up. Login always takes one.
local function clock() return tonumber(C.Call("GetTime")) or 0 end
function M:Soon(why, force)
  self.stale = why or self.stale or "change"
  if C.InCombat() then self.pending = self.stale return end
  if not force and self.lastAt and clock() - self.lastAt < M.DELAY then return end
  self.lastAt = clock()
  local w = self.stale
  self.stale = nil
  ns.Safe("dossier:capture", M.Capture, M, w)
end
function M:Flush()
  if self.stale or self.pending then self:Soon(self.stale or self.pending) end
end

function M:OnEnable()
  -- at login bags, zone and item names may not be loaded yet: one more
  -- picture 15 seconds later (the next change or step after that)
  self:On("PLAYER_ENTERING_WORLD", function(mod)
    mod:Soon("login", true)
    mod.stale, mod.lastAt = "after login", clock() - M.DELAY + 15
  end)
  for _, e in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "QUEST_ACCEPTED",
    "QUEST_REMOVED", "UPDATE_FACTION", "PLAYER_MONEY", "UNIT_PET", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "UPDATE_MACROS" }) do
    self:On(e, function(mod) mod:Soon(e:lower()) end)
  end
  self:On("PLAYER_REGEN_ENABLED", function(mod) mod:Flush() end)
  self:On("PLAYER_STARTED_MOVING", function(mod) mod:Flush() end)
  if C.Call("IsLoggedIn") then self:Soon("enable", true) end
end

function M:OnDisable() self.stale, self.pending = nil, nil end

function M:Activity()
  local r = ns.db.char.dossier
  return type(r) == "table" and r.at and ("record from " .. ns.Ago(time() - r.at)) or "no record yet"
end

ns.AddCommand("record", "save this character's full record now (/ride record); tools/char-report.ps1 makes the Markdown file", function()
  local rec = M:Capture("command")
  if rec then ns.Print("character record saved: it reaches the file at the next /reload or logout") else ns.Print("in combat: saved when the fight ends") end
end)
