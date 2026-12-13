-- Modules/Review.lua
-- The character review (Gary, 2026-12-13: "this is the kind of 'what next'
-- I'm hoping we can get from Outrider without having to do this manually").
-- An assessment of the character Outrider has on file, area by area, the way
-- a coach would read the character record (Modules/Dossier.lua): gear slot by
-- slot, weapons, spells to train and spells missing from the bars,
-- professions ready for the next rank, talent points, quests and bags; then a
-- short checklist of next steps that ticks itself off when the record shows
-- the step is done.
-- Fixed rules over Outrider's own data, no AI. A rule taken from Classic
-- (profession ranks, Backstab needs a dagger) says so. Nothing here casts,
-- buys, equips or moves: the page only shows text and opens other pages.
--
-- M.Findings(record, ctx) is pure (tests feed it a record and a context);
-- M:Context() gathers the context from the live modules.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("Review", {
  title = "Character review",
  phase = "P9",
  order = 97,
  defaults = {},
})
ns.Review = M

M.URGENT, M.HIGH, M.MEDIUM, M.LOW = 1, 2, 3, 4
M.PRIO_TEXT = { "Urgent", "High", "Medium", "Low" }
M.PRIO_COLOR = { "ff5050", "ff9933", "ffd100", "9d9d9d" }
M.AREAS = { "gear", "weapons", "training", "bars", "professions", "talents", "quests", "bags" }
M.AREA_TITLE = { gear = "Gear, slot by slot", weapons = "Weapons", training = "Spells to train",
  bars = "Spells not on your bars", professions = "Professions", talents = "Talents", quests = "Quests", bags = "Bags" }
M.DONE_KEEP = 12 -- ticked steps kept on the list

-- slots worth a look (shirt and tabard left out)
M.CHECK_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
M.SLOT_NAME = { "Head", "Neck", "Shoulders", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrists", "Hands",
  "Ring 1", "Ring 2", "Trinket 1", "Trinket 2", "Back", "Main hand", "Off hand", "Ranged", "Tabard" }
local ARMOR_SLOT = { [1] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true }
local ARMOR_RANK = { Cloth = 1, Leather = 2, Mail = 3, Plate = 4 }
local ARMOR_NAME = { "Cloth", "Leather", "Mail", "Plate" }
local CASTER = { MAGE = true, PRIEST = true, WARLOCK = true }
local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local PRIMARY = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
  "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" }
local STAT_NAME = { ITEM_MOD_STRENGTH_SHORT = "Strength", ITEM_MOD_AGILITY_SHORT = "Agility",
  ITEM_MOD_STAMINA_SHORT = "Stamina", ITEM_MOD_INTELLECT_SHORT = "Intellect", ITEM_MOD_SPIRIT_SHORT = "Spirit" }
local DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"

-- Classic profession ranks (wowpedia "Profession"): the cap each rank gives,
-- the skill and level the next rank needs. WoW Forever may differ: the
-- review says "check at your trainer".
M.RANKS = {
  [75] = { need = 50, level = 10, name = "Journeyman", cap = 150 },
  [150] = { need = 125, level = 20, name = "Expert", cap = 225 },
  [225] = { need = 200, level = 35, name = "Artisan", cap = 300 },
}
M.BOOK_RANKS = { Cooking = true, Fishing = true, ["First Aid"] = true } -- Expert comes from a book

local function list(t, max)
  local out = {}
  for i = 1, math.min(#t, max or #t) do out[i] = t[i] end
  local s = table.concat(out, ", ")
  if max and #t > max then s = s .. string.format(" and %d more", #t - max) end
  return s
end

local function money(c)
  if ns.Prices and ns.Prices.Money then return ns.Prices.Money(c or 0) end
  return tostring(c or 0) .. "c"
end

-- ------------------------------------------------------------------ gear
local function itemName(it) return it.name or ("item " .. tostring(it.id or "?")) end

-- share of an item's main stats your class uses (0..1), nil with no main stats
local function statUse(stats, weights)
  if type(stats) ~= "table" then return nil end
  local total, useful, names = 0, 0, {}
  for _, k in ipairs(PRIMARY) do
    local v = tonumber(stats[k])
    if v and v > 0 then
      total = total + v
      local w = tonumber(weights and weights[k]) or 0
      useful = useful + v * math.min(w, 1)
      if w < 0.15 then names[#names + 1] = STAT_NAME[k] end
    end
  end
  if total == 0 then return nil end
  return useful / total, names
end

local function emptySlot(slot, cls, level, known, gear)
  local main = gear[16]
  local twoHand = main and main.equip == "INVTYPE_2HWEAPON"
  if ARMOR_SLOT[slot] or slot == 15 then
    return level < 10 and M.MEDIUM or M.HIGH, "Anything for this slot adds armor (and often stats): quest rewards and vendors fill it cheaply."
  elseif slot == 2 or slot == 11 or slot == 12 then
    return M.MEDIUM, "Necks and rings carry only stats: watch quest rewards and green drops."
  elseif slot == 13 or slot == 14 then
    return M.LOW, "Trinkets are rare while levelling: take one when a quest offers it."
  elseif slot == 16 then
    return M.URGENT, "No weapon in your main hand."
  elseif slot == 17 then
    if twoHand then return nil end
    if cls == "ROGUE" or known["dual wield"] then
      return M.HIGH, "You can fight with two weapons: an empty off hand is lost damage."
    elseif SHIELD[cls] then
      return M.MEDIUM, "A shield adds a lot of armor while levelling."
    elseif CASTER[cls] or cls == "DRUID" then
      return M.LOW, "A held-in-off-hand item adds caster stats."
    end
  elseif slot == 18 then
    if cls == "HUNTER" then return M.URGENT, "A hunter's damage comes from the ranged weapon." end
    if cls == "ROGUE" or cls == "WARRIOR" then return M.MEDIUM, "A bow, gun or thrown weapon pulls enemies to you one at a time." end
    if CASTER[cls] and level >= 5 then return M.MEDIUM, "A wand is free damage that costs no mana." end
  end
  return nil
end

local function gearFindings(d, ctx, add)
  local gear, cls, level = d.gear or {}, ctx.class, ctx.level or 1
  local canWear = ctx.armorType
  local sum, n = 0, 0
  for _, slot in ipairs(M.CHECK_SLOTS) do
    local it = gear[slot] or gear[tostring(slot)]
    local where = M.SLOT_NAME[slot]
    if not it then
      local prio, why = emptySlot(slot, cls, level, ctx.known or {}, gear)
      if prio then add("gear", prio, "empty:" .. slot, where .. ": empty.", why) end
    else
      if it.ilvl and (it.quality or 1) < 5 then sum, n = sum + it.ilvl, n + 1 end
      local name = itemName(it)
      if it.quality == 0 then
        add("gear", M.URGENT, "grey:" .. slot, string.format("%s: %s is a grey (poor) item.", where, name),
          "Grey items have no bonuses: almost any green or white item is better.")
      elseif it.ilvl and level >= 8 and (it.quality or 1) < 5 then
        local gap = level - it.ilvl
        if gap >= 10 then
          add("gear", M.HIGH, "old:" .. slot, string.format("%s: %s is item level %d, far below your level %d.", where, name, it.ilvl, level),
            "One of your weakest pieces: a quest reward for your level beats it.")
        elseif gap >= 6 then
          add("gear", M.MEDIUM, "old:" .. slot, string.format("%s: %s is item level %d at your level %d.", where, name, it.ilvl, level),
            "Getting old: replace it when an upgrade comes along.")
        end
      end
      local use, wasted = statUse(it.stats, ctx.weights)
      if use and use < 0.2 and #wasted > 0 then
        add("gear", M.MEDIUM, "stats:" .. slot, string.format("%s: %s gives %s, which does little for a %s.", where, name,
          table.concat(wasted, " and "), (ctx.className or cls or "you"):lower()),
          "An item with your class's stats in this slot is a real upgrade even at the same item level.")
      end
      if it.duraMax and it.duraMax > 0 and it.dura and it.dura / it.duraMax < 0.2 then
        add("gear", M.URGENT, "repair:" .. slot, string.format("%s: %s is almost broken (%d/%d).", where, name, it.dura, it.duraMax),
          "Broken gear gives no stats and no armor: repair at any vendor with a hammer.")
      end
      local rank = ARMOR_RANK[it.type or ""]
      if ARMOR_SLOT[slot] and rank and canWear and rank < canWear then
        add("gear", M.LOW, "armor:" .. slot, string.format("%s: %s is %s; you can wear %s.", where, name, it.type, ARMOR_NAME[canWear]),
          "Heavier armor gives more of it; take it when the stats are as good.")
      end
    end
  end
  return n > 0 and (sum / n) or nil
end

-- --------------------------------------------------------------- weapons
local function weaponFindings(d, ctx, add)
  local gear, cls, known = d.gear or {}, ctx.class, ctx.known or {}
  local main, off = gear[16] or gear["16"], gear[17] or gear["17"]
  if cls == "ROGUE" and known["backstab"] and main and main.type ~= "Daggers" then
    if off and off.type == "Daggers" then
      add("weapons", M.MEDIUM, "rogue:dagger", string.format("Your dagger (%s) is in the off hand: Backstab and Ambush only work with a dagger in the main hand.", itemName(off)),
        "To open with Backstab, swap the two. Keeping the stronger weapon in the main hand is fine too: your Strike key then opens with Sinister Strike.")
    else
      add("weapons", M.LOW, "rogue:dagger", "Backstab needs a dagger in your main hand.",
        "With a sword or mace your Strike key opens with Sinister Strike instead; a dagger reward opens Backstab and Ambush.")
    end
  end
  local mdps = main and main.stats and tonumber(main.stats[DPS])
  local odps = off and off.stats and tonumber(off.stats[DPS])
  if mdps and odps and odps > mdps * 1.1 and not (cls == "ROGUE" and off.type == "Daggers" and known["backstab"]) then
    add("weapons", M.MEDIUM, "swap:hands", string.format("Your off hand (%s, %.1f DPS) hits harder than your main hand (%s, %.1f DPS).",
      itemName(off), odps, itemName(main), mdps), "The off hand does half damage: the stronger weapon belongs in the main hand.")
  end
  if cls == "ROGUE" and known["poisons"] and type(d.weaponBuffs) == "table" and not d.weaponBuffs.main then
    add("weapons", M.MEDIUM, "rogue:poison", "No poison on your main hand.",
      "Poisons add damage to every hit: make them with the Poisons skill (reagents from a poison vendor).")
  end
  if cls == "HUNTER" and (gear[18] or gear["18"]) then
    local ammo = 0
    for _, it in ipairs(d.bags or {}) do
      if it.type == "Projectile" then ammo = ammo + (tonumber(it.count) or 0) end
    end
    local bank = tonumber(ctx.bankAmmo) or 0
    local where = bank > 0 and string.format(" You have %d in your bank.", bank) or ""
    if ammo == 0 then
      add("weapons", M.URGENT, "hunter:ammo", "No ammo in your bags." .. where, "Without ammo there is no Auto Shot.")
    elseif ammo < 400 then
      add("weapons", M.HIGH, "hunter:ammo", string.format("Only %d ammo in your bags.%s", ammo, where), "A long quest trip uses 1000 or more.")
    end
  end
end

-- -------------------------------------------------------- training, bars
local function trainingFindings(d, ctx, add)
  local now = ctx.trainNow or {}
  if #now > 0 then
    local names = {}
    local cost = 0
    for _, sp in ipairs(now) do
      names[#names + 1] = sp.name
      cost = cost + (tonumber(sp.cost) or 0)
    end
    local why = ctx.trainSource == "estimate" and "From Outrider's spell list: open your class trainer once and this list becomes exact."
      or "From what your trainer showed you."
    if cost > 0 then why = why .. " Cost about " .. money(cost) .. "." end
    add("training", M.HIGH, "train", string.format("Visit your class trainer: %d new spell%s (%s).", #now, #now == 1 and "" or "s", list(names, 6)), why)
  end
  if ctx.trainNext and ctx.trainSoon and #ctx.trainSoon > 0 then
    local names = {}
    for _, sp in ipairs(ctx.trainSoon) do if sp.level == ctx.trainNext then names[#names + 1] = sp.name end end
    if #names > 0 then
      add("training", M.LOW, "train:next", string.format("At level %d: %s.", ctx.trainNext, list(names, 6)), "Worth a trip back to the trainer then.")
    end
  end
end

-- spells you know from your class that aren't on any bar (or in a macro on a bar)
function M.MissingFromBars(d, ctx)
  local onBar = {}
  local bodies = {}
  for _, m in ipairs(d.macros or {}) do if m.name then bodies[m.name] = (m.body or ""):lower() end end
  local text = {}
  for _, a in ipairs(d.actions or {}) do
    if a.kind == "spell" and a.name then onBar[a.name:lower()] = true
    elseif a.kind == "macro" and a.name and bodies[a.name] then text[#text + 1] = bodies[a.name] end
  end
  local all = table.concat(text, "\n")
  local out = {}
  for _, name in ipairs(ctx.classSpells or {}) do
    local low = name:lower()
    if not onBar[low] and not all:find(low, 1, true) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function barFindings(d, ctx, add)
  if not d.actions or #d.actions == 0 then return end
  local missing = M.MissingFromBars(d, ctx)
  if #missing > 0 then
    add("bars", M.MEDIUM, "bars", string.format("You know %s, but %s on any bar.", list(missing, 8), #missing == 1 and "it isn't" or "they aren't"),
      "A spell you can't press is a spell you don't use: drag it from the spellbook, or use the Macros page for ready-made keys.")
  end
end

-- ------------------------------------------------------- professions etc.
local function professionFindings(d, ctx, add)
  local level = ctx.level or 1
  for _, p in ipairs(d.professions or {}) do
    local rank = p.max and M.RANKS[p.max]
    local skill = tonumber(p.skill) or 0
    if rank and p.name then
      local book = M.BOOK_RANKS[p.name] and rank.name ~= "Journeyman" and " (for this one the rank may come from a book)" or ""
      if skill >= rank.need and level >= rank.level then
        local capped = skill >= p.max
        add("professions", capped and M.HIGH or M.MEDIUM, "rank:" .. p.name,
          string.format("%s %d/%d: train %s %s%s.", p.name, skill, p.max, rank.name, p.name, book),
          (capped and "You're at the cap: every skill point you'd earn now is lost. " or "")
            .. string.format("The next rank raises the cap to %d (Classic rule: skill %d and level %d; check at your trainer).", rank.cap, rank.need, rank.level))
      elseif skill >= p.max then
        add("professions", M.LOW, "rank:" .. p.name, string.format("%s %d/%d is at its cap.", p.name, skill, p.max),
          string.format("%s needs level %d (Classic rule); until then this skill can't grow.", rank.name, rank.level))
      end
    end
  end
end

local function talentFindings(d, ctx, add)
  local pts = tonumber(ctx.talentPoints) or 0
  if pts > 0 then
    add("talents", M.HIGH, "talents", string.format("%d talent point%s to spend.", pts, pts == 1 and "" or "s"),
      ctx.talentSummary or "Pick a build on the Talents page and follow it: the talent window then rings your next points.")
  end
end

local function questFindings(d, ctx, add)
  local level = ctx.level or 1
  local ready, hard, grey = {}, {}, {}
  for _, q in ipairs(d.quests or {}) do
    local t = q.title or ("quest " .. tostring(q.id))
    if q.complete then ready[#ready + 1] = t
    elseif q.level and q.level >= level + 4 then hard[#hard + 1] = string.format("%s [%d]", t, q.level)
    elseif q.level and q.level <= level - 8 then grey[#grey + 1] = string.format("%s [%d]", t, q.level) end
  end
  if #ready > 0 then
    add("quests", M.HIGH, "ready", string.format("Ready to hand in: %s.", list(ready, 6)), "Free XP and rewards waiting.")
  end
  if #hard > 0 then
    add("quests", M.LOW, "hard", string.format("Hard for your level: %s.", list(hard, 5)), "Leave these for later or bring a group.")
  end
  if #grey > 0 then
    add("quests", M.LOW, "grey", string.format("Little XP left in: %s.", list(grey, 5)), "Finish them if they're on your way, or drop them.")
  end
end

local function bagFindings(d, ctx, add)
  local space = d.bagSpace
  if type(space) == "table" and #space > 0 then
    local free, small = 0, {}
    for _, b in ipairs(space) do
      free = free + (tonumber(b.free) or 0)
      if b.bag > 0 and b.size and b.size < 10 then small[#small + 1] = string.format("%s (%d slots)", b.name or ("bag " .. b.bag), b.size) end
    end
    if free <= 2 then
      add("bags", M.HIGH, "full", string.format("Only %d free bag slot%s.", free, free == 1 and "" or "s"), "Loot you can't pick up is gold left behind.")
    elseif free <= 5 then
      add("bags", M.MEDIUM, "full", string.format("%d free bag slots.", free), "Sell or bank what you don't need before the next trip.")
    end
    local missing = 5 - #space
    if missing > 0 and (ctx.level or 1) >= 8 then
      add("bags", M.MEDIUM, "missing", string.format("%d empty bag slot%s: no bag in %s.", missing, missing == 1 and "" or "s", missing == 1 and "it" or "them"),
        "Even a small bag from a vendor or a tailor is cheap space.")
    end
    if #small > 0 and (ctx.level or 1) >= 15 then
      add("bags", M.LOW, "small", "Small bags: " .. list(small, 4) .. ".", "Bigger bags come from tailors and the auction house.")
    end
  end
  local greys, worth = 0, 0
  for _, it in ipairs(d.bags or {}) do
    if it.quality == 0 then
      greys = greys + 1
      worth = worth + (tonumber(it.sell) or 0) * (tonumber(it.count) or 1)
    end
  end
  if greys > 0 then
    add("bags", M.LOW, "greys", string.format("%d grey item%s to sell (about %s).", greys, greys == 1 and "" or "s", money(worth)),
      "Any vendor buys them; Outrider's sell list does it in one click at a vendor.")
  end
end

-- ------------------------------------------------------------------ build
-- record: the Dossier record; ctx: class, level, weights, armorType, known,
-- classSpells, trainNow/trainSoon/trainNext/trainSource, talentPoints,
-- talentSummary, bankAmmo. Returns { [area] = { findings } }, all findings
-- sorted, and the average item level.
function M.Findings(d, ctx)
  d, ctx = d or {}, ctx or {}
  local by, all = {}, {}
  for _, a in ipairs(M.AREAS) do by[a] = {} end
  local function add(area, prio, key, text, why)
    local f = { area = area, prio = prio, key = area .. ":" .. key, text = text, why = why }
    by[area][#by[area] + 1] = f
    all[#all + 1] = f
  end
  local avg
  for _, fn in ipairs({
    function() avg = gearFindings(d, ctx, add) end,
    function() weaponFindings(d, ctx, add) end,
    function() trainingFindings(d, ctx, add) end,
    function() barFindings(d, ctx, add) end,
    function() professionFindings(d, ctx, add) end,
    function() talentFindings(d, ctx, add) end,
    function() questFindings(d, ctx, add) end,
    function() bagFindings(d, ctx, add) end,
  }) do
    local ok, err = pcall(fn)
    if not ok then M.lastError = tostring(err) ns.Log:Debug("Review", "a check failed: %s", tostring(err)) end
  end
  local order = {}
  for i, a in ipairs(M.AREAS) do order[a] = i end
  local function cmp(a, b)
    if a.prio ~= b.prio then return a.prio < b.prio end
    if a.area ~= b.area then return order[a.area] < order[b.area] end
    return a.key < b.key
  end
  for _, a in ipairs(M.AREAS) do table.sort(by[a], cmp) end
  table.sort(all, cmp)
  return by, all, avg
end

-- --------------------------------------------------------------- checklist
-- The next steps: every Urgent and High finding, then What now's top picks.
-- A step that stops showing up in the findings is ticked off (done), and
-- stays ticked on the list for a while.
M.STEP_MAX = 10
function M.Steps(all, extra)
  local out = {}
  for _, f in ipairs(all) do
    if f.prio <= M.HIGH and #out < M.STEP_MAX then out[#out + 1] = { key = f.key, text = f.text, prio = f.prio } end
  end
  for _, e in ipairs(extra or {}) do
    if #out < M.STEP_MAX and e.key and e.text then out[#out + 1] = { key = "whatnow:" .. e.key, text = e.text, prio = M.MEDIUM, why = e.why } end
  end
  return out
end

-- store = { open = { key = { text, since } }, done = { { key, text, at } } }
function M.Track(store, steps, now)
  store.open = store.open or {}
  store.done = store.done or {}
  local current = {}
  for _, s in ipairs(steps) do
    current[s.key] = true
    if not store.open[s.key] then store.open[s.key] = { text = s.text, since = now } end
    store.open[s.key].text, store.open[s.key].prio = s.text, s.prio
  end
  for key, o in pairs(store.open) do
    if not current[key] then
      -- What now's picks come and go with where you are: only real findings tick
      if not key:find("^whatnow:") then table.insert(store.done, 1, { key = key, text = o.text, at = now }) end
      store.open[key] = nil
    end
  end
  for i = #store.done, M.DONE_KEEP + 1, -1 do store.done[i] = nil end
  return store
end

-- ------------------------------------------------------------------ live
local CLASS_NAME = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
  SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
local SKIP_SPELL = { attack = true, ["auto shot"] = true, shoot = true, throw = true }

local function isPassive(id)
  if not id then return false end
  local v = C.Call("C_Spell.IsSpellPassive", id)
  if v == nil then v = C.Call("IsPassiveSpell", id) end
  return C.Readable(v) == true
end

function M:Context()
  local cls = ns.PlayerClass and ns.PlayerClass() or nil
  local level = tonumber(C.Readable(C.Call("UnitLevel", "player"))) or 1
  local ctx = { class = cls, className = CLASS_NAME[cls or ""], level = level, known = {}, classSpells = {} }
  local GS = ns.GearScore
  if GS then
    local ok, w = pcall(GS.Weights, GS)
    ctx.weights = ok and w or nil
    ctx.armorType = GS.ArmorType and GS.ArmorType(cls, level) or nil
  end
  local info = ns.SpellInfo and ns.SpellInfo[cls or ""] or {}
  local book = ns.Spellbook and ns.Spellbook.All and ns.Spellbook:All() or {}
  for key, sp in pairs(book) do
    ctx.known[key] = true
    -- tracking (Track Beasts, Find Minerals) is switched from the minimap, not a bar
    if type(sp) == "table" and info[sp.name] and not SKIP_SPELL[key] and not key:find("^track ") and not key:find("^find ")
      and not isPassive(sp.id) then
      ctx.classSpells[#ctx.classSpells + 1] = sp.name
    end
  end
  local TS = ns.ClassPage and ns.ClassPage.TrainerSpells
  if TS then
    local ok, now, soon, nextLevel, source = pcall(TS, cls)
    if ok then ctx.trainNow, ctx.trainSoon, ctx.trainNext, ctx.trainSource = now, soon, nextLevel, source end
  end
  local K = ns.PageKit
  if K and K.classTalentPoints and level >= 10 then
    local ok, pts = pcall(K.classTalentPoints)
    ctx.talentPoints = ok and pts or nil
  end
  if ns.Talents and ns.Talents.Summary then
    local ok, s = pcall(ns.Talents.Summary, ns.Talents)
    ctx.talentSummary = ok and s or nil
  end
  -- ammo waiting in the bank (Inventory keeps the bank's counts by item ID)
  local inv = ns.db.global.inventory and ns.db.global.inventory[ns.db.key]
  if type(inv) == "table" and type(inv.bank) == "table" then
    local n = 0
    for id, count in pairs(inv.bank) do
      local it = tonumber(id) and C.ItemInfo(tonumber(id))
      if it and it.class == "Projectile" then n = n + (tonumber(count) or 0) end
    end
    ctx.bankAmmo = n
  end
  return ctx
end

function M:WhatNowPicks()
  local W = ns.WhatNow
  if not (W and W.Ranked) then return {} end
  local ok, list = pcall(W.Ranked, W, 3)
  if not ok or type(list) ~= "table" then return {} end
  local out = {}
  for _, c in ipairs(list) do out[#out + 1] = { key = c.key, text = c.title, why = c.why } end
  return out
end

-- the whole review for the character you're on
function M:Run()
  local d = ns.db.char.dossier
  if type(d) ~= "table" then return nil end
  local ctx = self:Context()
  local by, all, avg = M.Findings(d, ctx)
  local steps = M.Steps(all, self:WhatNowPicks())
  local store = type(ns.db.char.review) == "table" and ns.db.char.review or {}
  ns.db.char.review = M.Track(store, steps, time())
  -- the findings as plain lines, saved for the desktop snapshot (tools/snapshot_app.pyw)
  local lines = {}
  for _, f in ipairs(all) do
    lines[#lines + 1] = { prio = f.prio, area = f.area, text = f.text, why = f.why }
  end
  ns.db.char.review.findings = { at = time(), record = d.at, avg = avg, list = lines }
  return { record = d, ctx = ctx, by = by, all = all, avg = avg, steps = steps, store = ns.db.char.review }
end

-- a fresh review each time the record is saved, so the saved findings follow it
function M:AfterRecord()
  if not self.enabled then return end
  local ok, err = pcall(self.Run, self)
  if not ok then self:Debug("review after record failed: %s", tostring(err)) end
end

ns.AddCommand("review", "open your character review: gear, weapons, training, professions, talents, quests, bags and next steps", function()
  if C.InCombat() then ns.Print("the review opens after the fight") return end
  local H = ns.Hub
  if not (H and H.Build) then return end
  H:Build():Show()
  H:ShowTab("review")
end)

function M:Activity()
  local s = ns.db.char.review
  local n = 0
  for _ in pairs(type(s) == "table" and s.open or {}) do n = n + 1 end
  return n > 0 and string.format("%d next step%s", n, n == 1 and "" or "s") or "no review yet"
end
