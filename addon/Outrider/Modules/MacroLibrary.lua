-- Modules/MacroLibrary.lua  (P4-03 library tab, P4-04 installer)
-- Hub tab "Macros": the macro packs for this character's class (plus ALL),
-- each with its state (needs a spell / level / ready / installed / changed),
-- the filled-in text, a line-by-line explanation and Install / Update /
-- Remove / Pick up. Installing uses CreateMacro/EditMacro out of combat from
-- Gary's click; Outrider only edits or removes macros it installed itself
-- (tracked per character), never one Gary made.

local _, ns = ...
local C = ns.Compat
local UI = ns.UI
local E = ns.MacroEngine
local M = ns:NewModule("MacroLibrary", {
  title = "Macro library",
  phase = "P4",
  order = 61,
  defaults = { installed = {} },
})
ns.MacroLibrary = M

-- The text Outrider writes: quiet presses add a line to clear the "not ready
-- yet" text when it fits (Modules/HandyKeys.lua).
function M.Final(body)
  return ns.HandyKeys and ns.HandyKeys.Final(body) or body
end

-- A profession macro (Disenchant, Find) is for a character with that profession.
function M.HasProfession(e)
  if not e.profession then return true end
  local owned = ns.Crafter and ns.Crafter.Owned and ns.Crafter:Owned() or {}
  for _, prof in ipairs(e.profession) do if not owned[prof] then return false end end
  return true
end

-- Entries for this character: its class plus "ALL", sorted by name.
function M:Entries()
  local class = ns.PlayerClass()
  local out = {}
  for _, e in ipairs(ns.Data:All("macro")) do
    if (e.class == class or e.class == "ALL") and M.HasProfession(e) then out[#out + 1] = e end
  end
  -- the hunter Fight macro is written from the spellbook, not a pack
  if ns.HunterFight and ns.HunterFight.enabled then
    for _, kind in ipairs(ns.HunterFight:Kinds()) do
      local e = ns.HunterFight:Entry(kind)
      if not e.empty then
        -- each line's reason from the fight plan, shown line by line on the page
        e.kind, e.whys = kind, {}
        for _, l in ipairs(ns.HunterFight:Lines(kind)) do if l.why and l.why ~= "" then e.whys[l.text] = l.why end end
        out[#out + 1] = e
      end
    end
  end
  if ns.Crafter and ns.Crafter.enabled then
    for _, e in ipairs(ns.Crafter:Entries()) do out[#out + 1] = e end
  end
  -- the combined keys (Stop, Save, Burst, Recover, Team), written from the spellbook
  if ns.ComboKeys and ns.ComboKeys.enabled then
    for _, e in ipairs(ns.ComboKeys:Entries()) do out[#out + 1] = e end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Placeholder values available now (P4-05 adds food, drink and mount).
-- Placeholder values. Building them scans the bags and the rare list, so a
-- caller that checks many macros at once holds one copy (M:Hold): the Macros
-- page drew nothing in game (2026-11-19) because each of its ~60 icons rebuilt
-- them and the game stopped the script as too slow.
function M:Hold(fn, ...)
  local outer = self.held
  if not outer then self.held = self:Build() end
  local ok, a, b = pcall(fn, ...)
  if not outer then self.held = nil end
  if not ok then error(a, 0) end
  return a, b
end

function M:Values()
  return self.held or self:Build()
end

function M:Build()
  local v = {}
  local scan = ns.Modules:Get("RareScan")
  if scan then
    local names = {}
    for k in pairs(scan:Settings().watch) do if type(k) == "string" then names[#names + 1] = ns.TitleCase(k) end end
    table.sort(names)
    v.TARGET = names[1]
  end
  if ns.BagFood then
    if not ns.BagFood.food and not ns.BagFood.drink then ns.BagFood:Scan() end
    v.FOOD, v.DRINK = ns.BagFood.food, ns.BagFood.drink
  end
  if ns.RareMacros and ns.RareMacros.enabled then ns.RareMacros:Values(v) end
  -- From your bags: {HEALTHSTONE}, {POTION}, {BANDAGE} (the best of each: the
  -- one that sells for most), {QUESTITEM} (a usable quest item, the one picked
  -- up last), {TWOHAND} {ONEHAND} {SHIELD} (weapon swap: what you wear first)
  local best = {}
  local function offer(key, name, worth)
    if key and (not best[key] or worth > best[key].worth) then best[key] = { name = name, worth = worth } end
  end
  local WEAPON = { INVTYPE_2HWEAPON = "TWOHAND", INVTYPE_WEAPON = "ONEHAND", INVTYPE_WEAPONMAINHAND = "ONEHAND", INVTYPE_SHIELD = "SHIELD" }
  for slot = 16, 17 do
    local id = C.Readable(C.Call("GetInventoryItemID", "player", slot))
    if not id then
      local link = C.Readable(C.Call("GetInventoryItemLink", "player", slot))
      id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    local item = id and C.ItemInfo(id)
    if item and item.name and WEAPON[item.equipLoc or ""] then offer(WEAPON[item.equipLoc], item.name, 1e9) end
  end
  local questN = 0
  for bag = 0, 4 do
    for slot = 1, (C.Call("C_Container.GetContainerNumSlots", bag) or 0) do
      local info = C.Call("C_Container.GetContainerItemInfo", bag, slot)
      local id = type(info) == "table" and C.Readable(info.itemID)
      local item = id and C.ItemInfo(id)
      local name = item and item.name
      if type(name) == "string" then
        local worth = item.sellPrice or 0
        offer(name:find("Healthstone", 1, true) and "HEALTHSTONE" or name:find("Healing Potion", 1, true) and "POTION"
          or name:find("Bandage", 1, true) and "BANDAGE" or nil, name, worth)
        offer(WEAPON[item.equipLoc or ""], name, worth)
        if item.class == "Quest" and (C.Call("C_Item.GetItemSpell", id) or C.Call("GetItemSpell", id)) then
          questN = questN + 1
          offer("QUESTITEM", name, questN) -- later in the bags = picked up later
        end
      end
    end
  end
  for k, b in pairs(best) do v[k] = b.name end
  return v
end

function M:Missing(entry)
  for _, sp in ipairs(entry.needsSpells or {}) do
    if not (ns.Spellbook and ns.Spellbook:Known(sp)) then return "needs " .. sp end
  end
  local lvl = C.Call("UnitLevel", "player") or 0
  if entry.level and entry.level > lvl then return "level " .. entry.level end
  local _, missing = E.Fill(entry.body, self:Values())
  -- words, not the macro's placeholder names (tour 2026-11-19: "needs DRINK")
  local words = { FOOD = "food in your bags", DRINK = "a drink in your bags", MOUNT = "a mount", TARGET = "a watched rare",
    PET = "a pet", AMMO = "ammo", HEALTHSTONE = "a healthstone in your bags", POTION = "a healing potion in your bags",
    BANDAGE = "a bandage in your bags", QUESTITEM = "a quest item to use", TWOHAND = "a two-handed weapon",
    ONEHAND = "a one-handed weapon", SHIELD = "a shield" }
  for i, k in ipairs(missing) do missing[i] = words[k] or tostring(k):lower() end
  if #missing > 0 then return "needs " .. table.concat(missing, ", ") end
  return nil
end

-- "ready" | "installed" | "changed" | reason it can't be installed yet
function M:State(entry)
  local rec = self:Settings().installed[entry.name]
  if rec then
    local index = C.Call("GetMacroIndexByName", entry.name) or 0
    if index == 0 then
      -- Gone: forget it only when the game has shown its macros. Early at
      -- login the list is still empty, and forgetting then made Outrider
      -- treat its own Fight, Strike and Pet as the player's: no updates,
      -- no drag (bug 2026-12-04, Khreos kept only "Attack" on record).
      local acct, char = C.Call("GetNumMacros")
      if (tonumber(C.Readable(acct)) or 0) + (tonumber(C.Readable(char)) or 0) > 0 then
        self:Info("macro %s was deleted in the game: Outrider forgets it", entry.name)
        self:Settings().installed[entry.name] = nil
      end
    else
      local _, _, body = C.Call("GetMacroInfo", index)
      local want = M.Final((E.Fill(entry.body, self:Values())))
      if not E.Same(body, rec.body) and not self.mismatchLogged then
        self.mismatchLogged = true
        self:Debug("macro %s: game text %d chars, written %d chars", entry.name, type(body) == "string" and #body or -1, #rec.body)
      end
      return (E.Same(body, rec.body) and E.Same(body, want)) and "installed" or "changed"
    end
  end
  return self:Missing(entry) or "ready"
end

-- Did Outrider write this text? The last text it wrote, an earlier one, or
-- nothing but lines from those (and from the text it's about to write).
M.KEEP_PREV = 8
function M.Wrote(rec, text, new)
  if type(rec) ~= "table" or type(text) ~= "string" then return false end
  if E.Same(text, rec.body) then return true end
  for _, b in ipairs(rec.prev or {}) do if E.Same(text, b) then return true end end
  local ours = {}
  local function add(b) for line in tostring(b or ""):gmatch("[^\r\n]+") do ours[(line:gsub("%s+$", ""))] = true end end
  add(rec.body) add(new)
  for _, b in ipairs(rec.prev or {}) do add(b) end
  local any = false
  for line in text:gmatch("[^\r\n]+") do
    line = line:gsub("%s+$", "")
    if line ~= "" then
      if not ours[line] then return false end
      any = true
    end
  end
  return any
end

-- Macro slot limits: MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS. The client
-- defines them only once its macro window (Blizzard_MacroUI) has loaded:
-- before that they are nil (Gary's probe, 2026-11-30). Guessing 18 then
-- refused macros a hunter with 18 still had room for ("I can drag some but
-- not all", 2026-12-04; the modern client holds more). Unknown stays nil and
-- CreateMacro itself says when the slots are full.
function M.Limits()
  return tonumber(rawget(_G, "MAX_ACCOUNT_MACROS")), tonumber(rawget(_G, "MAX_CHARACTER_MACROS"))
end

function M:Install(entry, force)
  if not entry or type(entry.name) ~= "string" or type(entry.body) ~= "string" then return false, "invalid library entry" end
  if C.InCombat() then return false, "not in combat" end
  local why = self:Missing(entry)
  if why then return false, why end
  local body = M.Final((E.Fill(entry.body, self:Values())))
  if E.Errors(body) > 0 then return false, "macro has errors" end
  local installed = self:Settings().installed
  local index = C.Call("GetMacroIndexByName", entry.name) or 0
  if index > 0 and not installed[entry.name] then
    local _, _, current = C.Call("GetMacroInfo", index)
    current = C.Readable(current)
    -- Outrider's own text that lost its record (the login bug above): every
    -- line is one Outrider writes for it now. Taken back; anything else is
    -- the player's, and even a force flag must not overwrite it.
    if entry.dynamic and M.Wrote({ body = body }, current, body) then
      installed[entry.name] = { id = entry.id, body = current, t = time(), prev = {} }
      self:Info("macro %s: Outrider's own text, record restored", entry.name)
    else
      return false, "you already have a macro called " .. entry.name .. " that Outrider didn't make", "theirs"
    end
  end
  local perChar = entry.scope ~= "account"
  if index > 0 then
    local rec = installed[entry.name]
    local _, _, current = C.Call("GetMacroInfo", index)
    current = C.Readable(current)
    -- Ours if it's text Outrider wrote (now or before), or only lines
    -- Outrider wrote (bug 2026-11-23: Sheer's Fight macro came back from
    -- the game without its Thorns line; Outrider then refused to update it
    -- and the Macros page couldn't drag it). A line the player typed still
    -- blocks it, force or not.
    if not rec or not M.Wrote(rec, current, body) then
      return false, "macro text was changed outside Outrider; review it manually before updating"
    end
    local ok, result = pcall(EditMacro, index, entry.name, nil, body)
    if not ok or result == false then return false, "EditMacro failed" end
  else
    local acct, char = C.Call("GetNumMacros")
    local maxA, maxC = M.Limits()
    acct, char = tonumber(C.Readable(acct)) or 0, tonumber(C.Readable(char)) or 0
    local full = perChar and "no free character macro slot (" .. char .. " used): delete one in the game's macro window (/macro)"
      or "no free general macro slot (" .. acct .. " used): delete one in the game's macro window (/macro)"
    if perChar and maxC and char >= maxC then return false, full end
    if not perChar and maxA and acct >= maxA then return false, full end
    local ok, newIndex = pcall(CreateMacro, entry.name, entry.icon or "INV_MISC_QUESTIONMARK", body, perChar)
    if not ok or not newIndex or newIndex == 0 then
      self:Warn("CreateMacro %s refused (%d general, %d character macros): %s", entry.name, acct, char, tostring(newIndex))
      return false, full
    end
    index = newIndex
  end
  local old = installed[entry.name]
  local prev = old and old.prev or {}
  if old and old.body and not E.Same(old.body, body) then
    table.insert(prev, 1, old.body)
    while #prev > M.KEEP_PREV and ns.Archive:Pop("macroPrevBodies", prev, { path = "settings.installed[name].prev", keys = { name = entry.name }, scope = "char" }) do end
  end
  -- Remember what the game actually holds, not what we asked for (bug
  -- 2026-11-23: macros never edited by hand, yet the game's Fight differed from
  -- Outrider's record and Outrider stopped updating it). If the game kept
  -- something else, say so once in the log; the next update still treats a
  -- text made of Outrider's own lines as ours.
  local _, _, held = C.Call("GetMacroInfo", index)
  held = C.Readable(held)
  if type(held) == "string" and held ~= "" and not E.Same(held, body) then
    self:Warn("macro %s: the game kept %d chars, Outrider wrote %d", entry.name, #held, #body)
    table.insert(prev, 1, body)
    body = held
  end
  installed[entry.name] = { id = entry.id, body = body, t = time(), prev = prev, tree = old and old.tree or nil }
  self:Info("installed macro %s (%s, index %s, %d chars)", entry.name, entry.id, tostring(index), #body)
  return true, index
end

function M:Remove(entry)
  if not entry or type(entry.name) ~= "string" then return false, "invalid library entry" end
  if C.InCombat() then return false, "not in combat" end
  local rec = self:Settings().installed[entry.name]
  if not rec then return false, "Outrider didn't install this one" end
  local index = C.Call("GetMacroIndexByName", entry.name) or 0
  if index > 0 then
    local _, _, current = C.Call("GetMacroInfo", index)
    if not E.Same(C.Readable(current), rec.body) then
      return false, "macro text changed outside Outrider; not deleting player edits"
    end
    local ok, result = pcall(DeleteMacro, index)
    if not ok or result == false then return false, "DeleteMacro failed" end
  end
  self:Settings().installed[entry.name] = nil
  self:Info("removed macro %s", entry.name)
  return true
end

-- --------------------------------------------------------------- P4-09
-- Export the library macros this character installed as an OTR1: string.
-- Only library ids travel; the importing character fills the text itself
-- (its own food, watchlist, spell names), so no foreign macro text is ever
-- installed.
M.KIND, M.VERSION = "macros", 1

function M:Export()
  local ids = {}
  for name, rec in pairs(self:Settings().installed) do if rec.id then ids[#ids + 1] = rec.id end end
  table.sort(ids)
  if #ids == 0 then return nil, "no library macros installed on this character" end
  return ns.Serialize.Export({ kind = self.KIND, v = self.VERSION, from = ns.db.key, ids = ids })
end

-- Returns installed, skipped (list of "name: reason")
function M:Import(text)
  local p, err = ns.Serialize.Import(text)
  if not p then return nil, err end
  if type(p) ~= "table" or p.kind ~= self.KIND then return nil, "this string is not an Outrider macro export" end
  if type(p.v) ~= "number" or p.v > self.VERSION then return nil, "made by a newer Outrider" end
  if type(p.ids) ~= "table" then return nil, "no macros in this string" end
  -- A copied string is untrusted; never let it cause unbounded CreateMacro
  -- operations even when the player explicitly clicks Import.
  if #p.ids < 1 or #p.ids > 120 then return nil, "macro set size is invalid" end
  local checked = {}
  for _, id in ipairs(p.ids) do
    if type(id) ~= "string" or #id < 1 or #id > 100 or checked[id] then
      return nil, "duplicate or invalid macro id"
    end
    checked[id] = true
  end
  local byId = {}
  for _, e in ipairs(self:Entries()) do byId[e.id] = e end
  local installed, skipped = 0, {}
  for _, id in ipairs(p.ids) do
    local e = type(id) == "string" and byId[id]
    if not e then
      skipped[#skipped + 1] = tostring(id) .. ": not for this class"
    else
      local ok, why = self:Install(e)
      if ok then installed = installed + 1 else skipped[#skipped + 1] = e.name .. ": " .. tostring(why) end
    end
  end
  self:Info("imported %d macros from %s, skipped %d", installed, tostring(p.from), #skipped)
  return installed, skipped
end

function M:Activity()
  local n = 0
  for _ in pairs(self:Settings().installed) do n = n + 1 end
  return string.format("%d library macros for you, %d installed", #self:Entries(), n)
end

-- --------------------------------------------------------------- tab
local STATE_COLOR = { ready = "text", installed = "good", changed = "warn" }

-- Build- and level-aware list (requirement 2026-11-18: a rogue sees only rogue
-- macros, with recommendations based on the character's
-- build and level). Entries() is already this class only; Sections()
-- orders them: Recommended for you (the fight keys written for your build,
-- then pack macros for your build and level), From level N (not yet), and
-- Other builds (tagged for another talent tree of your class).
M.SPEC_TAG = { survival = "sv", marksmanship = "mm", beastmastery = "bm", ["beast mastery"] = "bm" }
local function specTagOf(e, trees)
  for _, t in ipairs(e.tags or {}) do
    local tag = M.SPEC_TAG[t] or t
    for _, tree in ipairs(trees) do if tree == tag then return tag end end
  end
end

function M:Sections()
  local FP = ns.FightPlan
  local plan = FP and FP.Plan and FP.Plan()
  local trees = plan and plan.trees or {}
  local spec = FP and FP.enabled and FP:Spec() or "levelling"
  local level = tonumber(C.Readable(C.Call("UnitLevel", "player"))) or 1
  local rec, recPack, later, other = {}, {}, {}, {}
  for _, e in ipairs(self:Entries()) do
    local tag = specTagOf(e, trees)
    local st = self:State(e)
    if e.dynamic then rec[#rec + 1] = e
    elseif tag and spec ~= "levelling" and tag ~= spec then other[#other + 1] = e
    elseif (e.level and e.level > level) or not (st == "ready" or st == "installed" or st == "changed") then later[#later + 1] = e
    else recPack[#recPack + 1] = e end
  end
  table.sort(later, function(a, b) return (a.level or 0) < (b.level or 0) end)
  local out = {}
  local function section(title, list)
    if #list == 0 then return end
    out[#out + 1] = { header = title }
    for _, e in ipairs(list) do out[#out + 1] = e end
  end
  -- your own macros that miss big parts of your build's rotation (FightPlan check)
  local own = {}
  for _, f in ipairs(FP and FP.findings or {}) do
    if not (FP.dismissed and FP.dismissed[f.name]) then
      own[#own + 1] = { id = "own:" .. f.name, name = f.name, body = f.body or "", own = true, finding = f, class = ns.PlayerClass() }
    end
  end
  section("Your macros: a better fit is available", own)
  section("Recommended for you", rec)
  section(#rec > 0 and "Also good for your build" or "Recommended for you", recPack)
  section("Not yet (level or spell to learn)", later)
  section("Other builds of your class", other)
  return out, spec, level
end

-- The Macros page itself is Modules/MacroTree.lua (the skill-tree layout, 2026-11-19).
