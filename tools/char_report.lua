-- tools/char_report.lua
-- Turns what Outrider saved into one Markdown file per character, for
-- analysis (Gary, 2026-12-13). Read-only: it reads the SavedVariables file
-- and the quest data pack and writes reports\<Name>-<Realm>.md (kept local,
-- .gitignore). Run through tools/char-report.ps1.
--   lua tools/char_report.lua <Outrider.lua> <out dir> [quests Data.lua] [name filter] [stamp]
--   lua tools/char_report.lua <Outrider.lua> --list        one line per character: key, level, class, record time
-- "stamp" names the file "Outrider snapshot - <Name-Realm> - <date time>.md" (the desktop snapshot window).

local svPath, outDir, questPath, filter, stamp = arg[1], arg[2], arg[3], arg[4], arg[5] == "stamp"
if not (svPath and outDir) then
  io.write("usage: lua tools/char_report.lua <Outrider.lua> <out dir> [quests Data.lua] [name filter]\n")
  os.exit(2)
end

local function load(path)
  return dofile("tools/svload.lua").Load(path)
end

local sv = assert(load(svPath))
local DB = sv.Outrider_DB or {}
local quests = {}
if questPath and questPath ~= "" then
  local q = load(questPath)
  quests = q and q.Outrider_DataQuests and q.Outrider_DataQuests.quests or {}
end

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local QUALITY = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom" }
local NL = "\n"

local function coins(c)
  c = tonumber(c)
  if not c then return "?" end
  return string.format("%dg %ds %dc", math.floor(c / 10000), math.floor(c / 100) % 100, c % 100)
end
local function date(t) return t and os.date("%Y-%m-%d %H:%M", t) or "?" end
local function cell(v)
  if v == nil then return "" end
  return (tostring(v):gsub("|", "/"):gsub("\n", " "))
end
local function pct(a, b) if a and b and b > 0 then return string.format("%.1f%%", a / b * 100) end return "?" end
local function num(v) if type(v) == "number" then return (v == math.floor(v)) and tostring(v) or string.format("%.2f", v) end return "" end
-- the quest data pack first, then the titles the game gave, then Outrider's own quest diary
local function questName(id, d, diary)
  local q = quests[id]
  if q then return q[1], q[2] end
  local t = d.questNames and (d.questNames[id] or d.questNames[tostring(id)])
  local seen = diary and diary[id]
  return t or (seen and seen.name) or ("quest " .. tostring(id)), seen and seen.lvl, true
end
-- enchant id from an item link: item:id:enchant:...
local STAT_SHORT = { ITEM_MOD_STRENGTH_SHORT = "Str", ITEM_MOD_AGILITY_SHORT = "Agi", ITEM_MOD_STAMINA_SHORT = "Sta",
  ITEM_MOD_INTELLECT_SHORT = "Int", ITEM_MOD_SPIRIT_SHORT = "Spi", ITEM_MOD_ATTACK_POWER_SHORT = "AP",
  ITEM_MOD_CRIT_RATING_SHORT = "Crit", ITEM_MOD_HIT_RATING_SHORT = "Hit" }
-- "+2 Agi, 7.3 DPS, 51 armor" from the item's stats
local function bonuses(stats)
  if type(stats) ~= "table" then return nil end
  local out = {}
  for k, v in pairs(stats) do
    if k == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then out[#out + 1] = string.format("%.1f DPS", v)
    elseif k == "RESISTANCE0_NAME" then out[#out + 1] = string.format("%d armor", v)
    else
      local n = STAT_SHORT[k] or k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):lower()
      out[#out + 1] = string.format("+%s %s", tostring(v), n)
    end
  end
  table.sort(out)
  return #out > 0 and table.concat(out, ", ") or nil
end

local function enchant(link)
  local e = type(link) == "string" and link:match("item:%d+:(%d*)")
  return e and e ~= "" and e ~= "0" and e or nil
end

local function report(key, char, global)
  local out = {}
  local function w(s) out[#out + 1] = s or "" end
  local function row(cols) w("| " .. table.concat(cols, " | ") .. " |") end
  local function head(cols)
    row(cols)
    local sep = {}
    for i = 1, #cols do sep[i] = "---" end
    row(sep)
  end
  local d = char.dossier or {}
  local who = d.who or {}
  local meta = char.meta or {}
  local level = who.level or meta.level
  w(string.format("# %s: level %s %s %s", key, tostring(level or "?"), tostring(who.race or meta.race or ""), tostring(who.class or meta.class or "")))
  w()
  if not char.dossier then
    w("_No full record yet: log in on this character with the new Outrider build, play a minute, then log out._")
    w()
  end
  w(string.format("Record taken %s (%s), Outrider %s, game %s.", date(d.at), tostring(d.why or "?"), tostring(d.addon or "?"), tostring(d.gameBuild or "?")))
  if d.failed then
    w("Parts that could not be read this time (last good values kept): " .. table.concat(d.failed, ", ") .. ".")
    for part, e in pairs(d.errors or {}) do w("- " .. part .. ": `" .. tostring(e) .. "`") end
  end
  w()

  -- summary
  w("## Summary")
  w()
  head({ "What", "Value" })
  row({ "Name", cell(who.name) .. (who.realm and (" (" .. who.realm .. ")") or "") })
  row({ "Level", cell(level) })
  row({ "XP", who.xp and string.format("%s / %s (%s)", who.xp, who.xpMax, pct(who.xp, who.xpMax)) or "" })
  row({ "Rested XP", who.rested and string.format("%s (%s of a level)", who.rested, pct(who.rested, who.xpMax)) or "none" })
  row({ "Money", coins(who.money) })
  row({ "Race / class / sex", string.format("%s / %s / %s", cell(who.race), cell(who.class), who.sex == 2 and "male" or who.sex == 3 and "female" or "?") })
  row({ "Faction", cell(who.faction) })
  row({ "Guild", who.guild and (who.guild .. " (" .. tostring(who.guildRank) .. ")") or "none" })
  row({ "Where", string.format("%s%s, map %s at %s, %s", cell(who.zone), who.subzone and (" / " .. who.subzone) or "", cell(who.mapID),
    who.x and string.format("%.1f", who.x * 100) or "?", who.y and string.format("%.1f", who.y * 100) or "?") })
  row({ "Hearthstone", cell(who.bind) })
  row({ "Logins", cell(meta.logins) .. (meta.lastLogin and (", last " .. date(meta.lastLogin)) or "") })
  w()

  -- the Review page's findings, saved in game with each record (Modules/Review.lua)
  local rv = type(char.review) == "table" and char.review or {}
  local f = type(rv.findings) == "table" and rv.findings or nil
  w("## Review: what to fix, most urgent first")
  w()
  if not f then
    w("_No review saved yet: it is saved with the record by the newer Outrider build (or open the Review page)._")
  else
    local PRIO = { "Urgent", "High", "Medium", "Low" }
    local counts = { 0, 0, 0, 0 }
    for _, l in ipairs(f.list or {}) do if counts[l.prio] then counts[l.prio] = counts[l.prio] + 1 end end
    w(string.format("Reviewed %s from the record of %s. Average item level %s. %d urgent, %d high, %d medium, %d low.",
      date(f.at), date(f.record), f.avg and string.format("%.0f", f.avg) or "?", counts[1], counts[2], counts[3], counts[4]))
    w()
    local open = {}
    for k, s in pairs(type(rv.open) == "table" and rv.open or {}) do open[#open + 1] = { k = k, s = s } end
    table.sort(open, function(a, b)
      local pa, pb = type(a.s) == "table" and a.s.prio or 9, type(b.s) == "table" and b.s.prio or 9
      if pa ~= pb then return pa < pb end
      return tostring(a.k) < tostring(b.k)
    end)
    if #open > 0 then
      w("**Next steps**")
      w()
      for _, o in ipairs(open) do w("- [ ] " .. cell(type(o.s) == "table" and o.s.text or o.k)) end
      local done = {}
      for _, s in ipairs(type(rv.done) == "table" and rv.done or {}) do done[#done + 1] = s end
      for i = 1, math.min(5, #done) do -- newest first
        local s = done[i]
        w("- [x] " .. cell(type(s) == "table" and s.text or s) .. (type(s) == "table" and s.at and (" (" .. date(s.at) .. ")") or ""))
      end
      w()
    end
    if #(f.list or {}) == 0 then
      w("Nothing to fix.")
    else
      head({ "Priority", "Area", "What", "Why" })
      for _, l in ipairs(f.list) do row({ PRIO[l.prio] or "?", cell(l.area), cell(l.text), cell(l.why) }) end
    end
  end
  w()

  -- stats
  local s = d.stats
  if s then
    w("## Stats")
    w()
    -- UnitStat: the total twice (this client), then what gear and buffs add and what debuffs take
    head({ "Stat", "Total", "From gear and buffs", "Lowered by" })
    for _, n in ipairs({ "Strength", "Agility", "Stamina", "Intellect", "Spirit" }) do
      local t = s.primary and s.primary[n] or {}
      row({ n, num(t[2] or t[1]), num(t[3]), num(t[4]) })
    end
    w()
    head({ "Combat", "Value" })
    row({ "Health", num(s.health) })
    row({ "Power (mana, rage, energy)", num(s.power) })
    if s.armor then row({ "Armor", num(s.armor[2]) .. " (base " .. num(s.armor[1]) .. ")" }) end
    if s.attackPower then row({ "Attack power", num((s.attackPower[1] or 0) + (s.attackPower[2] or 0) + (s.attackPower[3] or 0)) }) end
    if s.rangedAttackPower then row({ "Ranged attack power", num((s.rangedAttackPower[1] or 0) + (s.rangedAttackPower[2] or 0) + (s.rangedAttackPower[3] or 0)) }) end
    if s.damage then row({ "Melee damage", string.format("%s - %s (off hand %s - %s)", num(s.damage[1]), num(s.damage[2]), num(s.damage[3]), num(s.damage[4])) }) end
    if s.attackSpeed then row({ "Melee speed", num(s.attackSpeed[1]) .. (s.attackSpeed[2] and (" / off hand " .. num(s.attackSpeed[2])) or "") }) end
    if s.rangedDamage then row({ "Ranged", string.format("speed %s, damage %s - %s", num(s.rangedDamage[1]), num(s.rangedDamage[2]), num(s.rangedDamage[3])) }) end
    row({ "Crit (melee / ranged)", num(s.crit) .. "% / " .. num(s.rangedCrit) .. "%" })
    row({ "Dodge / parry / block", num(s.dodge) .. "% / " .. num(s.parry) .. "% / " .. num(s.block) .. "%" })
    row({ "Hit bonus (melee / spell)", num(s.hit) .. " / " .. num(s.spellHit) })
    if s.defense then row({ "Defense", num((s.defense[1] or 0) + (s.defense[2] or 0)) }) end
    row({ "Bonus healing", num(s.healing) })
    if s.manaRegen then row({ "Mana regen (not casting / casting)", num(s.manaRegen[1]) .. " / " .. num(s.manaRegen[2]) }) end
    w()
    head({ "School", "Spell damage", "Spell crit", "Resistance" })
    for _, n in ipairs({ "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane" }) do
      local r = s.resist and s.resist[n] or {}
      row({ n, num(s.spellDamage and s.spellDamage[n]), num(s.spellCrit and s.spellCrit[n]), num(r[2]) })
    end
    w()
  end

  -- talents
  local tl = d.talents
  if tl then
    w("## Talents")
    w()
    w(string.format("Spent %s, unspent %s.", tostring(tl.spent), tostring(tl.unspent)))
    w()
    for _, tab in ipairs(tl.tabs or {}) do
      local picks = {}
      for _, t in ipairs(tab.talents or {}) do picks[#picks + 1] = string.format("%s %d/%d", t.name, t.rank or 0, t.max or 0) end
      w(string.format("- **%s** (%s): %s", tostring(tab.name), tostring(tab.spent), #picks > 0 and table.concat(picks, ", ") or "nothing yet"))
    end
    w()
  end

  -- gear
  w("## Worn gear")
  w()
  head({ "Slot", "Item", "ID", "Item level", "Quality", "Type", "Bonuses", "Enchant", "Durability" })
  for slot = 1, 19 do
    local g = d.gear and (d.gear[slot] or d.gear[tostring(slot)])
    if g then
      row({ cell(g.slot), cell(g.name), cell(g.id), cell(g.ilvl), cell(QUALITY[g.quality] or g.quality), cell(g.type),
        cell(bonuses(g.stats)), cell(enchant(g.link)), g.duraMax and (g.dura .. "/" .. g.duraMax) or "" })
    end
  end
  w()

  -- bags
  local names = {}
  for _, b in ipairs(d.bags or {}) do if b.id and b.name then names[b.id] = b.name end end
  for _, g in pairs(d.gear or {}) do if g.id and g.name then names[g.id] = g.name end end
  for id, n in pairs(d.itemNames or {}) do names[tonumber(id)] = n end
  if type(d.weaponBuffs) == "table" then
    local function hand(h, label)
      if not h then return label .. ": nothing" end
      return string.format("%s: on%s%s", label, h.minutes and (", " .. h.minutes .. " min left") or "",
        h.charges and h.charges > 0 and (", " .. h.charges .. " charges") or "")
    end
    w("Weapon buffs (poisons, stones, oils): " .. hand(d.weaponBuffs.main, "main hand") .. "; " .. hand(d.weaponBuffs.off, "off hand") .. ".")
    w()
  end

  w("## Bags")
  w()
  if type(d.bagSpace) == "table" and #d.bagSpace > 0 then
    local parts, free, total = {}, 0, 0
    for _, b in ipairs(d.bagSpace) do
      parts[#parts + 1] = string.format("%s %d/%d free", b.name or (b.bag == 0 and "Backpack" or ("bag " .. b.bag)), b.free or 0, b.size or 0)
      free, total = free + (b.free or 0), total + (b.size or 0)
    end
    w(string.format("Space: %d of %d slots free (%s); %d bag slot%s empty.", free, total, table.concat(parts, ", "),
      5 - #d.bagSpace, 5 - #d.bagSpace == 1 and "" or "s"))
    w()
  end
  if d.bags and #d.bags > 0 then
    local merged, order = {}, {}
    for _, b in ipairs(d.bags) do
      local k = b.id or b.name
      if not merged[k] then merged[k] = { b = b, count = 0 } order[#order + 1] = k end
      merged[k].count = merged[k].count + (b.count or 1)
    end
    head({ "Item", "ID", "Count", "Quality", "Type", "Item level", "Sells for (each)" })
    for _, k in ipairs(order) do
      local b, n = merged[k].b, merged[k].count
      row({ cell(b.name), cell(b.id), tostring(n), cell(QUALITY[b.quality] or b.quality),
        cell(b.type) .. (b.subtype and (" / " .. b.subtype) or ""), cell(b.ilvl), b.sell and coins(b.sell) or "" })
    end
  else
    w("_Not read yet._")
  end
  w()

  -- bank and mail counts (Inventory module)
  local inv = global.inventory and global.inventory[key]
  if type(inv) == "table" then
    for _, part in ipairs({ { "bank", "Bank (last time the bank was open)" }, { "mail", "Mailbox (last time the mailbox was open)" } }) do
      local t = inv[part[1]]
      if type(t) == "table" and next(t) then
        w("## " .. part[2])
        w()
        head({ "Item", "ID", "Count" })
        local ids = {}
        for id in pairs(t) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
        for _, id in ipairs(ids) do row({ cell(names[tonumber(id)] or ""), cell(id), cell(t[id]) }) end
        w()
      end
    end
  end

  -- professions
  local profs = d.professions
  local recipes = char.professions or {}
  if (profs and #profs > 0) or next(recipes) then
    w("## Professions")
    w()
    head({ "Profession", "Skill", "Max", "Recipes known" })
    local seen = {}
    for _, p in ipairs(profs or {}) do
      local r = recipes[p.name]
      local n = 0
      for _ in pairs(r and r.recipes or {}) do n = n + 1 end
      row({ cell(p.name), cell(p.skill), cell(p.max), tostring(n) })
      seen[p.name or ""] = true
    end
    for name, r in pairs(recipes) do
      if not seen[name] and type(r) == "table" then
        local n = 0
        for _ in pairs(r.recipes or {}) do n = n + 1 end
        row({ cell(name), cell(r.skill), cell(r.max), tostring(n) })
      end
    end
    w()
  end

  -- quest log
  w("## Quests in the log")
  w()
  if d.quests and #d.quests > 0 then
    for _, q in ipairs(d.quests) do
      local reward = {}
      if q.xp and q.xp > 0 then reward[#reward + 1] = q.xp .. " XP" end
      if q.money and q.money > 0 then reward[#reward + 1] = coins(q.money) end
      w(string.format("- **%s** [%s] (quest %s)%s%s", tostring(q.title), tostring(q.level), tostring(q.id),
        q.complete and ": **ready to hand in**" or (q.failed and ": failed" or ""),
        #reward > 0 and (", reward " .. table.concat(reward, ", ")) or ""))
      for _, o in ipairs(q.objectives or {}) do
        w(string.format("  - %s%s", tostring(o.text or "?"), o.done and " (done)" or ""))
      end
    end
  else
    w("_None, or not read yet._")
  end
  w()

  -- completed quests
  local done = d.completed or {}
  w(string.format("## Quests completed (%d)", #done))
  w()
  if #done > 0 then
    local diary = {}
    for _, e in ipairs((global.questHistory or {})[key] or {}) do
      if type(e) == "table" and e.id and e.name then diary[e.id] = { name = e.name, lvl = e.lvl } end
    end
    local list = {}
    for _, id in ipairs(done) do
      local name, lv, forever = questName(id, d, diary)
      list[#list + 1] = { id = id, name = name .. (forever and " (not in the quest data)" or ""), level = lv or 0 }
    end
    table.sort(list, function(a, b)
      local la, lb = a.level > 0 and a.level or 999, b.level > 0 and b.level or 999
      if la ~= lb then return la < lb end
      return a.id < b.id
    end)
    head({ "Level", "Quest", "ID" })
    for _, q in ipairs(list) do row({ q.level > 0 and tostring(q.level) or "?", cell(q.name), tostring(q.id) }) end
  else
    w("_Not read yet._")
  end
  w()

  -- reputation
  w("## Reputation")
  w()
  if d.reputation and #d.reputation > 0 then
    head({ "Faction", "Standing", "Progress", "At war" })
    for _, f in ipairs(d.reputation) do
      if f.header and not f.value then
        row({ "**" .. cell(f.name) .. "**" .. (f.collapsed and " (collapsed in your panel: its factions weren't listed)" or ""), "", "", "" })
      else
        local prog = (f.value and f.min and f.max) and string.format("%d / %d", f.value - f.min, f.max - f.min) or num(f.value)
        row({ (f.child and "  " or "") .. cell(f.name), STANDING[f.standing or 0] or cell(f.standing), prog, f.atWar and "yes" or "" })
      end
    end
  else
    w("_Not read yet._")
  end
  w()

  -- spells
  local book = char.spellbook and char.spellbook.spells
  if type(book) == "table" and next(book) then
    w("## Spells known")
    w()
    local list = {}
    for _, sp in pairs(book) do
      if type(sp) == "table" then list[#list + 1] = sp.name .. (sp.rank and (" (rank " .. sp.rank .. ")") or "") end
    end
    table.sort(list)
    w(table.concat(list, ", ") .. ".")
    w()
  end

  -- pet
  local pet = d.pet
  if pet then
    w("## Pet")
    w()
    head({ "What", "Value" })
    row({ "Name / family", cell(pet.name) .. " / " .. cell(pet.family) })
    row({ "Level", cell(pet.level) })
    row({ "XP", (pet.xpMax and pet.xpMax > 0) and (pet.xp .. " / " .. tostring(pet.xpMax) .. " (" .. pct(pet.xp, pet.xpMax) .. ")") or "not read (the pet wasn't loaded yet)" })
    row({ "Health / power", num(pet.health) .. " / " .. num(pet.power) })
    if pet.armor then row({ "Armor", num(pet.armor[2]) }) end
    if pet.damage then row({ "Damage", num(pet.damage[1]) .. " - " .. num(pet.damage[2]) }) end
    for _, n in ipairs({ "Strength", "Agility", "Stamina", "Intellect", "Spirit" }) do
      local t = pet.stats and pet.stats[n]
      if t and (t[2] or 0) > 0 then row({ n, num(t[2]) }) end
    end
    row({ "Abilities on its bar", table.concat(pet.abilities or {}, ", ") })
    w()
  end

  -- buffs
  if d.buffs and #d.buffs > 0 then
    local b = {}
    for _, a in ipairs(d.buffs) do b[#b + 1] = a.name end
    w("## Buffs when the record was taken")
    w()
    w(table.concat(b, ", ") .. ".")
    w()
  end

  -- action bars
  if d.actions and #d.actions > 0 then
    w("## Action bars")
    w()
    head({ "Slot", "Bar", "Kind", "Name" })
    for _, a in ipairs(d.actions) do
      row({ tostring(a.slot), tostring(math.floor((a.slot - 1) / 12) + 1), cell(a.kind), cell(a.name or a.id) })
    end
    w()
  end

  -- macros
  if d.macros and #d.macros > 0 then
    w("## Macros")
    w()
    for _, m in ipairs(d.macros) do
      w(string.format("**%s** (%s)", tostring(m.name), m.scope))
      w()
      w("```")
      w(tostring(m.body or ""))
      w("```")
      w()
    end
  end

  -- quest history counts
  local qh = global.questHistory and global.questHistory[key]
  if type(qh) == "table" then
    local n = 0
    for _ in pairs(qh) do n = n + 1 end
    w("## Quest history kept by Outrider")
    w()
    w(string.format("%d quests with the times Outrider saw them taken or handed in.", n))
    w()
  end
  return table.concat(out, NL)
end

if outDir == "--list" then
  for key, char in pairs(DB.chars or {}) do
    if type(char) == "table" then
      local d = type(char.dossier) == "table" and char.dossier or {}
      local who, meta = d.who or {}, char.meta or {}
      io.write(string.format("%s\t%s\t%s\t%s\n", key, tostring(who.level or meta.level or "?"),
        tostring(who.class or meta.class or "?"), d.at and date(d.at) or "no record"))
    end
  end
  os.exit(0)
end

local made = 0
for key, char in pairs(DB.chars or {}) do
  if type(char) == "table" and (not filter or filter == "" or key:lower():find(filter:lower(), 1, true)) then
    local text = report(key, char, DB.global or {})
    local file = outDir .. "/" .. key:gsub("[^%w%-]", "_") .. ".md"
    if stamp then file = outDir .. "/Outrider snapshot - " .. key:gsub("[^%w%-]", "_") .. " - " .. os.date("%Y-%m-%d %H%M") .. ".md" end
    local f = assert(io.open(file, "w"))
    f:write(text, NL)
    f:close()
    made = made + 1
    io.write(string.format("wrote %s%s\n", file, char.dossier and "" or "  (no full record yet)"))
  end
end
if made == 0 then io.write("no character matched\n") end
