-- tools/fight_plan_fixes.lua  (2026-11-22)
-- Applied by tools/build_fight_plans.lua to the research catalog before it is
-- written to Data/FightPlans.lua. The draft (docs/fight_macro_catalog_draft.lua)
-- stays as the 2026-11-18 research; these are the fixes measured or found since:
--
--  1. ",null" does not hold on Forever (FOREVER_CONSTRAINTS, Gul's paladin
--     2026-11-21): a "/castsequence X,null" recasts X on every press. Every
--     such line becomes
--       * a DoT sequence padded with the filler, sized to the DoT
--         (Shadow Word: Pain + 5 Smites, Bane,Corruption,Immolate + 4 Shadow
--         Bolts...). It never parks, so it goes LAST and cooldown spells sit
--         above it (they fall through while cooling down);
--       * the hunter loop Mark, Auto Shot, Sting, Arcane x2, Sting, Arcane x2,
--         which parks on Arcane Shot's cooldown (never re-sends Auto Shot);
--       * a modifier line for once-in-a-while spells (Battle Shout on Alt,
--         totems and Power Word: Shield on Ctrl, Wing Clip and Hamstring on Shift);
--       * a pre-pull line for the paladin's first Seal.
--  2. The wand as a spam filler ("/cast !Shoot") moves to Shift: pressing it
--     again restarts the wand like !Auto Shot did (C16b), and a wand finish is
--     the player's call when mana runs low.
--  3. Lava Burst was removed from Forever (Nov 3 notes, foreverchanges.pro).
--  4. The Heal keys of druid, priest, paladin and shaman are rebuilt for the
--     most healing per second with sane mana (research 2026-11-22, scratchpad
--     macro_research.md; copied into docs/HEAL_MACRO_RESEARCH_2026-11-22.md):
--     a HoT then the efficient heal in one sequence sized to the HoT, the fast
--     heal on Ctrl, the emergency combo on Shift, the class mana cooldown on
--     Alt (Outrider adds the best mana potion after it, Modules/ManaCare.lua).
-- Everything stays verified = false until the fight logs agree.

local PAD = { Smite = 5, ["Shadow Bolt"] = 4, ["Mind Flay"] = 3, ["Drain Life"] = 4, ["Lightning Bolt"] = 4,
  ["Heroic Strike"] = 3, Wrath = 3, Fireball = 3, Frostbolt = 3 }
local DEFAULT_PAD = { PRIEST = "Smite", WARLOCK = "Shadow Bolt", SHAMAN = "Lightning Bolt", WARRIOR = "Heroic Strike" }

local function copy(t)
  local o = {}
  for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end
  return o
end

-- strings ("same line as before") to full slots, per key list
local function resolve(list)
  local by, out = {}, {}
  for _, b in ipairs(list) do
    local s = {}
    for _, sl in ipairs(b.slots) do
      if type(sl) == "table" then by[sl.line] = sl s[#s + 1] = copy(sl)
      elseif by[sl] then s[#s + 1] = copy(by[sl]) end
    end
    out[#out + 1] = { from = b.from, slots = s }
  end
  return out
end

local function uniq(list)
  local seen, out = {}, {}
  for _, n in ipairs(list) do if not seen[n] then seen[n] = true out[#out + 1] = n end end
  return out
end

local function modsUsed(slots)
  local used = {}
  for _, sl in ipairs(slots) do
    for m in sl.line:gmatch("mod:(%a+)") do used[m] = true end
    if sl.line:find("%[mod[%],]") then used.shift, used.ctrl, used.alt = true, true, true end
  end
  return used
end
local function freeMod(slots, prefs)
  local used = modsUsed(slots)
  for _, m in ipairs(prefs) do if not used[m] then return m end end
end

-- "/castsequence [c] reset=x A,B,null" -> cond, reset, { A, B }
local function parseNull(line)
  local rest = line:match("^/castsequence%s+(.+),null$")
  if not rest then return nil end
  local cond = rest:match("^(%b[])") or ""
  rest = rest:sub(#cond + 1):match("^%s*(.-)$")
  local reset, list = rest:match("^reset=(%S+)%s+(.+)$")
  if not list then return nil end
  local spells = {}
  for n in list:gmatch("[^,]+") do spells[#spells + 1] = n end
  return cond, reset, spells
end

local function plainSpell(line)
  local sp = line:match("^/cast%s+([^%[;][^;]*)$")
  return sp and sp:match("^%s*(.-)%s*$")
end

local function fixBracket(cls, key, b)
  local slots = b.slots
  -- 3. Lava Burst is gone: the opener pulls with Lightning Bolt, the cooldown line goes
  local keep = {}
  local hasBoltOpener = false
  for _, sl in ipairs(slots) do if sl.line == "/cast [nocombat] Lightning Bolt" then hasBoltOpener = true end end
  for _, sl in ipairs(slots) do
    if sl.line:find("Lava Burst", 1, true) then
      if sl.line == "/cast [nocombat] Lava Burst" and not hasBoltOpener then
        sl.line, sl.spells, sl.why = "/cast [nocombat] Lightning Bolt", { "Lightning Bolt" }, "pulls from range (Lava Burst was removed on Forever)"
        keep[#keep + 1] = sl
      end
    else keep[#keep + 1] = sl end
  end
  slots = keep
  -- 2. the wand moves to Shift, near the top
  local wandAt
  for i, sl in ipairs(slots) do if sl.line == "/cast !Shoot" then wandAt = i end end
  local hasShiftWand = false
  for _, sl in ipairs(slots) do if sl.line == "/cast [mod:shift] !Shoot" then hasShiftWand = true end end
  if wandAt then
    local w = table.remove(slots, wandAt)
    if not hasShiftWand and freeMod(slots, { "shift" }) then
      w.line, w.kind, w.keep, w.why = "/cast [mod:shift] !Shoot", "utility", 3, "Shift: the wand (when mana runs low)"
      local at = 1
      while slots[at] and (slots[at].kind == "target" or slots[at].kind == "guard" or slots[at].kind == "control") do at = at + 1 end
      table.insert(slots, at, w)
    end
  end
  -- the damage filler for padding sequences
  local pad, padAt
  for i, sl in ipairs(slots) do
    local sp = sl.kind == "filler" and plainSpell(sl.line)
    if sp and PAD[sp] then pad, padAt = sp, i end
  end
  pad = pad or DEFAULT_PAD[cls]
  -- 1. every ",null" line
  local out, last = {}, {}
  local hasArcane = false
  for _, sl in ipairs(slots) do if sl.line == "/cast Arcane Shot" then hasArcane = true end end
  local seqMade
  for _, sl in ipairs(slots) do
    local cond, reset, spells = parseNull(sl.line)
    if not spells then
      out[#out + 1] = sl
    elseif cls == "HUNTER" and key == "ranged" then
      local s = {}
      for _, n in ipairs(spells) do s[#s + 1] = n end
      local sting = false
      for _, n in ipairs(spells) do if n == "Serpent Sting" then sting = true end end
      if hasArcane then
        s[#s + 1] = "Arcane Shot"
        if sting then
          s[#s + 1] = "Arcane Shot"
          s[#s + 1] = "Serpent Sting"
          for _, n in ipairs({ "Arcane Shot", "Arcane Shot" }) do s[#s + 1] = n end
        end
        sl.why = "Mark, Auto Shot, Sting, then Arcane Shot on cooldown (the line waits on it, the press goes on): Sting again about every 15 s"
      else
        s[#s + 1] = "Raptor Strike"
        sl.why = "Auto Shot once, Sting, then Raptor Strike when it reaches you (out of range the line waits, Auto Shot isn't sent again)"
      end
      sl.line = "/castsequence " .. cond .. (cond ~= "" and " " or "") .. "reset=" .. reset .. " " .. table.concat(s, ",")
      sl.spells, sl.kind = uniq(s), "once"
      out[#out + 1] = sl
      seqMade = true
    elseif reset:find("target", 1, true) and (spells[#spells] == "Shadow Word: Pain" or spells[1] == "Shadow Word: Pain"
        or cls == "WARLOCK" or spells[1] == "Flame Shock" or spells[#spells] == "Rend") then
      -- a DoT sequence: pad with the filler, put it last
      local s = {}
      for _, n in ipairs(spells) do s[#s + 1] = n end
      local earthShock = false
      for _, x in ipairs(slots) do if x.line == "/cast Earth Shock" then earthShock = true end end
      if cls == "SHAMAN" and key == "melee" and earthShock and not (padAt and pad == "Lightning Bolt") then
        -- enhancement: the shocks share a cooldown, so Flame Shock, Earth Shock alternate and park
        sl.line = "/castsequence " .. cond .. (cond ~= "" and " " or "") .. "reset=" .. reset .. " Flame Shock,Earth Shock"
        sl.spells, sl.kind, sl.why = { "Flame Shock", "Earth Shock" }, "cooldown", "Flame Shock, then Earth Shock on the shared shock cooldown, round and round"
        out[#out + 1] = sl
      else
        local p = (cls == "WARRIOR") and "Heroic Strike" or pad
        if spells[1] == "Demoralizing Shout" then
          table.remove(s, 1)
          local m = freeMod(slots, { "ctrl", "alt" })
          if m then out[#out + 1] = { line = "/cast [mod:" .. m .. "] Demoralizing Shout", spells = { "Demoralizing Shout" }, kind = "utility", keep = 5,
            why = (m == "ctrl" and "Ctrl" or "Alt") .. ": Demoralizing Shout (they hit softer)" } end
        end
        if spells[1] == "Vampiric Embrace" then
          s = { "Vampiric Embrace", "Shadow Word: Pain", p, p, p, "Shadow Word: Pain", p }
        else
          for _ = 1, PAD[p] or 4 do s[#s + 1] = p end
        end
        sl.line = "/castsequence " .. cond .. (cond ~= "" and " " or "") .. "reset=" .. reset .. " " .. table.concat(s, ",")
        sl.spells, sl.kind, sl.keep = uniq(s), "filler", 2
        sl.why = table.concat(uniq(spells), ", ") .. ", then " .. p .. " while it ticks; again on a new target"
        last[#last + 1] = sl
        seqMade = true
      end
    else
      -- once-in-a-while spells
      local n = spells[1]
      local name = n:gsub("^!", "")
      if name == "Battle Shout" then
        local m = freeMod(slots, { "alt", "ctrl" })
        if m then sl.line, sl.kind, sl.keep, sl.why = "/cast [mod:" .. m .. "] Battle Shout", "utility", 5, (m == "alt" and "Alt" or "Ctrl") .. ": Battle Shout (3 minutes)" out[#out + 1] = sl end
      elseif name == "Searing Totem" or name == "Call of the Elements" then
        local m = freeMod(slots, { "ctrl", "alt" })
        if m then sl.line, sl.kind, sl.keep, sl.why = "/cast [mod:" .. m .. "] " .. name, "utility", 5, (m == "ctrl" and "Ctrl" or "Alt") .. ": " .. name out[#out + 1] = sl end
      elseif name == "Power Word: Shield" then
        local m = freeMod(slots, { "ctrl", "alt" })
        if m then sl.line, sl.kind, sl.keep, sl.why = "/cast [mod:" .. m .. ",@player] Power Word: Shield", "utility", 4, (m == "ctrl" and "Ctrl" or "Alt") .. ": shield yourself" out[#out + 1] = sl end
      elseif name == "Wing Clip" or name == "Hamstring" then
        local m = freeMod(slots, { "shift", "ctrl" })
        if m then sl.line, sl.kind, sl.keep, sl.why = "/cast [mod:" .. m .. "] " .. name, "utility", 5, (m == "shift" and "Shift" or "Ctrl") .. ": " .. name .. " (slows it)" out[#out + 1] = sl end
      elseif name == "Aspect of the Monkey" then
        sl.line, sl.kind, sl.keep, sl.why = "/cast [combat] !Aspect of the Monkey", "control", 6, "in melee, Monkey on when the strikes are cooling down"
        last[#last + 1] = sl
      elseif name:find("^Seal of") then
        sl.line, sl.kind, sl.keep, sl.why = "/cast [nocombat] " .. name, "buff", 3, "Seal before the pull (it lasts 30 s)"
        out[#out + 1] = sl
      else
        error("fight_plan_fixes: no rule for " .. sl.line)
      end
    end
  end
  -- the padded sequence replaces the plain filler it pads with
  if seqMade and padAt then
    local p = slots[padAt]
    for i = #out, 1, -1 do if out[i] == p then table.remove(out, i) end end
  end
  if cls == "HUNTER" and seqMade then
    for i = #out, 1, -1 do if out[i].line == "/cast Arcane Shot" then table.remove(out, i) end end
  end
  for _, sl in ipairs(last) do out[#out + 1] = sl end
  b.slots = out
end

-- 4. Heal keys. U = who you point at (mouseover), else your friendly target or you.
local U = "[@mouseover,help,nodead][]"
local function S(line, spells, kind, keep, why) return { line = line, spells = spells, kind = kind, keep = keep, why = why } end
local CANCEL = S("/cancelform", {}, "control", 1, "out of a form first: no heal works in one")

local HEAL = {}
HEAL.DRUID = {
  { from = 1, slots = { CANCEL, S("/cast " .. U .. " Healing Touch", { "Healing Touch" }, "heal", 1, "heals who you point at, your friendly target, or you") } },
  { from = 4, slots = { CANCEL,
    S("/castsequence " .. U .. " reset=target Rejuvenation,Healing Touch,Healing Touch,Healing Touch,Healing Touch", { "Rejuvenation", "Healing Touch" }, "heal", 1,
      "Rejuvenation (12 s), then Healing Touch while it ticks; Rejuvenation comes round as it runs out") } },
  { from = 12, slots = { CANCEL,
    S("/cast [mod:ctrl] Healing Touch", { "Healing Touch" }, "heal", 3, "Ctrl: one big Healing Touch"),
    S("/castsequence " .. U .. " reset=target Rejuvenation,Regrowth,Regrowth,Healing Touch", { "Rejuvenation", "Regrowth", "Healing Touch" }, "heal", 1,
      "Rejuvenation, Regrowth twice (the most healing per mana on Forever), Healing Touch; about 10 s, as long as Rejuvenation") } },
  { from = 25, slots = { CANCEL,
    S("/cast [mod:shift] Nature's Swiftness", { "Nature's Swiftness" }, "cooldown", 3, "Shift: Nature's Swiftness, then an instant Healing Touch"),
    S("/cast [mod:shift/ctrl] Healing Touch", { "Healing Touch" }, "heal", 3, "Shift or Ctrl: Healing Touch"),
    S("/castsequence " .. U .. " reset=target Rejuvenation,Regrowth,Swiftmend,Healing Touch", { "Rejuvenation", "Regrowth", "Swiftmend", "Healing Touch" }, "heal", 1,
      "Rejuvenation, Regrowth, Swiftmend (it doesn't use up the HoTs on Forever; waits on its 15 s cooldown), Healing Touch") } },
  { from = 40, slots = { CANCEL,
    S("/cast [mod:alt,@player] Innervate", { "Innervate" }, "cooldown", 2, "Alt: Innervate on yourself (6 minutes), then the mana potion"),
    S("/cast [mod:ctrl] Healing Touch", { "Healing Touch" }, "heal", 3, "Ctrl: one big Healing Touch"),
    S("/castsequence " .. U .. " reset=target Rejuvenation,Regrowth,Regrowth,Healing Touch", { "Rejuvenation", "Regrowth", "Healing Touch" }, "heal", 1,
      "Rejuvenation, Regrowth twice, Healing Touch") } },
  { from = 40, slots = { CANCEL,
    S("/cast [mod:alt,@player] Innervate", { "Innervate" }, "cooldown", 2, "Alt: Innervate on yourself (6 minutes), then the mana potion"),
    S("/cast [mod:shift] Nature's Swiftness", { "Nature's Swiftness" }, "cooldown", 3, "Shift: Nature's Swiftness, then an instant Healing Touch"),
    S("/cast [mod:shift/ctrl] Healing Touch", { "Healing Touch" }, "heal", 3, "Shift or Ctrl: Healing Touch"),
    S("/castsequence " .. U .. " reset=target Rejuvenation,Regrowth,Swiftmend,Healing Touch", { "Rejuvenation", "Regrowth", "Swiftmend", "Healing Touch" }, "heal", 1,
      "Rejuvenation, Regrowth, Swiftmend, Healing Touch") } },
  { from = 40, slots = { CANCEL,
    S("/cast [mod:alt,@player] Innervate", { "Innervate" }, "cooldown", 2, "Alt: Innervate on yourself (6 minutes), then the mana potion"),
    S("/cast [mod:shift] Nature's Swiftness", { "Nature's Swiftness" }, "cooldown", 3, "Shift: Nature's Swiftness, then an instant Healing Touch"),
    S("/cast [mod:shift] Healing Touch;[mod:ctrl] Wild Growth", { "Healing Touch", "Wild Growth" }, "heal", 3, "Shift: Healing Touch; Ctrl: Wild Growth (the party)"),
    S("/castsequence " .. U .. " reset=target Rejuvenation,Regrowth,Swiftmend,Healing Touch", { "Rejuvenation", "Regrowth", "Swiftmend", "Healing Touch" }, "heal", 1,
      "Rejuvenation, Regrowth, Swiftmend, Healing Touch") } },
}
local SHIELD = "[mod:shift] Power Word: Shield"
HEAL.PRIEST = {
  { from = 1, slots = { S("/cast " .. U .. " Lesser Heal", { "Lesser Heal" }, "heal", 1, "heals who you point at, your friendly target, or you") } },
  { from = 6, slots = { S("/cast " .. SHIELD .. ";" .. U .. " Lesser Heal", { "Power Word: Shield", "Lesser Heal" }, "heal", 1, "Shift: Power Word: Shield; plain: Lesser Heal") } },
  { from = 8, slots = { S("/cast " .. SHIELD, { "Power Word: Shield" }, "cooldown", 3, "Shift: Power Word: Shield"),
    S("/castsequence " .. U .. " reset=target Renew,Lesser Heal,Lesser Heal,Lesser Heal,Lesser Heal", { "Renew", "Lesser Heal" }, "heal", 1,
      "Renew (15 s), then Lesser Heal while it ticks") } },
  { from = 16, slots = { CANCEL, S("/cast " .. SHIELD, { "Power Word: Shield" }, "cooldown", 3, "Shift: Power Word: Shield"),
    S("/castsequence " .. U .. " reset=target Renew,Heal,Heal,Heal,Heal", { "Renew", "Heal" }, "heal", 1, "Renew, then Heal while it ticks (about 13 s against Renew's 15)") } },
  { from = 20, slots = { CANCEL, S("/cast " .. SHIELD .. ";[mod:ctrl] Flash Heal", { "Power Word: Shield", "Flash Heal" }, "cooldown", 3, "Shift: shield; Ctrl: Flash Heal when it must land now"),
    S("/castsequence " .. U .. " reset=target Renew,Heal,Heal,Heal,Heal", { "Renew", "Heal" }, "heal", 1, "Renew, then Heal while it ticks") } },
  { from = 30, slots = { S("/stopmacro [channeling]", {}, "guard", 1, "doesn't cut Penance short"),
    S("/cast " .. SHIELD .. ";[mod:ctrl] Flash Heal", { "Power Word: Shield", "Flash Heal" }, "cooldown", 3, "Shift: shield; Ctrl: Flash Heal"),
    S("/cast " .. U .. " Penance", { "Penance" }, "cooldown", 2, "Penance whenever it is off cooldown"),
    S("/castsequence " .. U .. " reset=target Renew,Heal,Heal,Heal,Heal", { "Renew", "Heal" }, "heal", 1, "Renew, then Heal while it ticks") } },
  { from = 40, slots = { CANCEL, S("/cast " .. SHIELD .. ";[mod:ctrl] Flash Heal", { "Power Word: Shield", "Flash Heal" }, "cooldown", 3, "Shift: shield; Ctrl: Flash Heal"),
    S("/castsequence " .. U .. " reset=target Renew,Greater Heal,Greater Heal,Greater Heal,Greater Heal", { "Renew", "Greater Heal" }, "heal", 1,
      "Renew, then Greater Heal (the most healing per mana)") } },
  { from = 40, slots = { S("/stopmacro [channeling]", {}, "guard", 1, "doesn't cut Penance short"),
    S("/cast " .. SHIELD .. ";[mod:ctrl] Flash Heal", { "Power Word: Shield", "Flash Heal" }, "cooldown", 3, "Shift: shield; Ctrl: Flash Heal"),
    S("/cast " .. U .. " Penance", { "Penance" }, "cooldown", 2, "Penance whenever it is off cooldown"),
    S("/castsequence " .. U .. " reset=target Renew,Greater Heal,Greater Heal,Greater Heal,Greater Heal", { "Renew", "Greater Heal" }, "heal", 1, "Renew, then Greater Heal") } },
  { from = 40, slots = { CANCEL, S("/cast [mod:alt] Inner Focus", { "Inner Focus" }, "cooldown", 2, "Alt: Inner Focus (the next heal is free), then the mana potion"),
    S("/cast " .. SHIELD .. ";[mod:ctrl] Flash Heal", { "Power Word: Shield", "Flash Heal" }, "cooldown", 3, "Shift: shield; Ctrl: Flash Heal"),
    S("/castsequence " .. U .. " reset=target Renew,Greater Heal,Flash Heal,Greater Heal,Greater Heal", { "Renew", "Greater Heal", "Flash Heal" }, "heal", 1,
      "Renew, Greater Heal, Flash Heal, two Greater Heals: mixed heals for Litany of Light, about 12 s") } },
}
HEAL.PALADIN = {
  { from = 1, slots = { S("/cast " .. U .. " Holy Light", { "Holy Light" }, "heal", 1, "Holy Light: the most healing per second and per mana") } },
  { from = 20, slots = { S("/cast [mod:ctrl] Flash of Light;" .. U .. " Holy Light", { "Flash of Light", "Holy Light" }, "heal", 1, "Plain: Holy Light; Ctrl: Flash of Light when little is missing") } },
  { from = 30, slots = { S("/cast [mod:shift] Divine Favor", { "Divine Favor" }, "cooldown", 3, "Shift: Divine Favor, then Holy Shock (a sure crit)"),
    S("/cast [mod:shift] Holy Shock;[mod:ctrl] Flash of Light;" .. U .. " Holy Light", { "Holy Shock", "Flash of Light", "Holy Light" }, "heal", 1,
      "Shift: Holy Shock; Ctrl: Flash of Light; plain: Holy Light") } },
}
HEAL.SHAMAN = {
  { from = 1, slots = { S("/cast " .. U .. " Healing Wave", { "Healing Wave" }, "heal", 1, "Healing Wave: the efficient heal") } },
  { from = 20, slots = { S("/cast [mod:ctrl] Lesser Healing Wave;" .. U .. " Healing Wave", { "Lesser Healing Wave", "Healing Wave" }, "heal", 1, "Plain: Healing Wave; Ctrl: Lesser Healing Wave when it must land fast") } },
  { from = 20, slots = { S("/cast [mod:shift] Nature's Swiftness", { "Nature's Swiftness" }, "cooldown", 3, "Shift: Nature's Swiftness, then an instant Healing Wave"),
    S("/cast [mod:shift] Healing Wave;[mod:ctrl] Lesser Healing Wave;" .. U .. " Healing Wave", { "Lesser Healing Wave", "Healing Wave" }, "heal", 1,
      "Shift: Healing Wave; Ctrl: Lesser Healing Wave; plain: Healing Wave") } },
  { from = 40, slots = { S("/cast [mod:shift] Nature's Swiftness", { "Nature's Swiftness" }, "cooldown", 3, "Shift: Nature's Swiftness, then an instant Healing Wave"),
    S("/cast [mod:shift] Healing Wave;[mod:ctrl] Chain Heal", { "Healing Wave", "Chain Heal" }, "heal", 3, "Shift: Healing Wave; Ctrl: Chain Heal"),
    S("/castsequence " .. U .. " reset=target Riptide,Healing Wave,Healing Wave,Healing Wave,Lesser Healing Wave", { "Riptide", "Healing Wave", "Lesser Healing Wave" }, "heal", 1,
      "Riptide, three Healing Waves, Lesser Healing Wave: 12 s, as long as Riptide's cooldown") } },
}

-- later identical slots back to "same line as before" strings
local function compress(list)
  local seen = {}
  for _, b in ipairs(list) do
    for i, sl in ipairs(b.slots) do
      local key = sl.line
      local prev = seen[key]
      if prev and prev.kind == sl.kind and prev.keep == sl.keep and prev.why == sl.why and table.concat(prev.spells or {}, "|") == table.concat(sl.spells or {}, "|") then
        b.slots[i] = key
      else
        seen[key] = sl
      end
    end
  end
  return list
end

-- 5. Gated spells (2026-11-22, Gary: "the hunter macro knows when the target
-- dodged"): the game itself refuses Mongoose Bite, Overpower, Execute... until
-- their moment, so they sit where a refusal costs nothing (last line). Added:
--   * paladin Hammer of Wrath (44, target under 20%): last line of Fight;
--   * warlock Shadowburn is NOT gated (it fires whenever it's ready and spends
--     a Soul Shard), so it moves from a plain line to Alt: your finisher call.
local function gated(cls, key, list)
  if cls == "PALADIN" and key == "melee" then
    -- on every bracket with no required spells: the builder leaves a /cast
    -- line out until the spell is learned, so it simply appears at 44
    for _, b in ipairs(list) do
      b.slots[#b.slots + 1] = S("/cast Hammer of Wrath", {}, "reactive", 4,
        "target under 20% health: the game only lets it fire then, so it sits last")
    end
  end
  -- Warrior: Charge only works in Battle Stance and a refusal ends the press,
  -- so out of combat in another stance the press switches to Battle Stance
  -- first and the next one charges (Gary, 2026-11-22)
  if cls == "WARRIOR" then
    for _, b in ipairs(list) do
      for _, sl in ipairs(b.slots) do
        if sl.line == "/cast [nocombat] Charge" then
          sl.line = "/cast [nocombat,stance:1] Charge;[nocombat] Battle Stance"
          sl.why = "opens the pull from range; in another stance the first press goes to Battle Stance, the next one charges"
        end
      end
    end
  end
  if cls == "WARLOCK" then
    for _, b in ipairs(list) do
      for _, sl in ipairs(b.slots) do
        if sl.line == "/cast Shadowburn" then
          local m = freeMod(b.slots, { "alt", "ctrl", "shift" })
          if m then
            sl.line, sl.kind, sl.why = "/cast [mod:" .. m .. "] Shadowburn", "utility",
              (m == "alt" and "Alt" or m == "ctrl" and "Ctrl" or "Shift") .. ": Shadowburn to finish it (uses a Soul Shard)"
          else sl.line = nil end
        end
      end
      local keep = {}
      for _, sl in ipairs(b.slots) do if sl.line then keep[#keep + 1] = sl end end
      b.slots = keep
    end
  end
end

-- 6. Warrior Fight key (2026-11-28, Gary: "the best damage all the way
-- through, rage to the best of its ability"; research: Warcraft Tavern and
-- Method Forever levelling guides, docs/FIGHT_MACRO_RESEARCH_2026-11-18.md
-- section "Warrior, rage"). Before: Rend sat in "Rend, Heroic Strike x3".
-- Heroic Strike counts as cast the moment it's queued, so mashing the key
-- re-cast Rend every 4 presses (10 rage each, a 9-21 s bleed). Now:
--   * the free and gated hits first, where a refusal costs nothing: Victory
--     Rush (free, after a kill), Execute (target under 20%), the big strike
--     on cooldown, Overpower (after a dodge, 5 rage), Whirlwind for fury,
--     Revenge for protection;
--   * Bloodrage in combat on its cooldown (off the global cooldown: free rage);
--   * last "Rend,Heroic Strike,Charge": Rend once per target, then one Heroic
--     Strike, then the sequence waits on Charge, which can't fire in melee
--     (sequences park on a refused step, C16), until a new target or the
--     fight ends. Heroic Strike less often (Gary, 2026-11-29; Icy Veins and
--     Mobalytics: the swing it replaces gives no rage, so mashing it starves
--     Overpower, Mortal Strike and Execute while levelling);
--   * Shift on the first cast line: Heroic Strike now, when the rage bar is
--     high (off the global cooldown, so the rest of the press still runs).
-- Battle Shout is not on Fight any more: the Pull key casts it once per
-- fight while it's missing, and the Strike key has it on Alt.
-- The gated lines name no required spell: the builder leaves a /cast line
-- out until it's learned. When a macro is full, Bloodrage goes first, then
-- (fury) Overpower.
local REND = "/castsequence reset=combat/target Rend,Heroic Strike,Charge"
local function copy(sl) return { line = sl.line, spells = sl.spells, kind = sl.kind, keep = sl.keep, why = sl.why } end
local function warrior(specName, list)
  for _, b in ipairs(list) do
    local head, big, mods, rend = {}, {}, {}, false
    for _, sl in ipairs(b.slots) do
      local l = sl.line or ""
      if l:find("Rend", 1, true) then rend = true
      elseif l == "/cast Heroic Strike" or l == "/cast Whirlwind" then -- re-added in place
      elseif l:find("Battle Shout", 1, true) then -- Pull and Strike have it
      elseif l:find("^/cast %[mod:") then mods[#mods + 1] = sl
      elseif l == "/cast Mortal Strike" or l == "/cast Bloodthirst" or l == "/cast Shield Slam" then big[#big + 1] = sl
      elseif l:find("Charge;", 1, true) then
        local c = copy(sl)
        -- the Pull key switches stance; Charge alone here keeps Fight under 255
        c.line = "/cast [mod:shift] Heroic Strike;[nocombat] Charge"
        c.why = "Shift: Heroic Strike now, when your rage is high; out of combat Charge (the Pull key switches to Battle Stance)"
        head[#head + 1] = c
      else head[#head + 1] = sl end
    end
    local out = {}
    for _, sl in ipairs(head) do out[#out + 1] = sl end
    local fury, prot = specName == "fury", specName == "prot"
    out[#out + 1] = S("/cast [combat] Bloodrage", {}, "cooldown", 6, "in a fight, on its cooldown: free rage (off the global cooldown)")
    out[#out + 1] = S("/cast Victory Rush", {}, "reactive", 3, "after a kill: free hit and a heal (the game only allows it then)")
    out[#out + 1] = S("/cast Execute", {}, "reactive", 3, "target under 20%: the game only allows it then")
    for _, sl in ipairs(big) do sl.keep = 3 out[#out + 1] = sl end
    if fury then out[#out + 1] = S("/cast Whirlwind", {}, "cooldown", 4, "on cooldown (Berserker Stance)") end
    if prot then out[#out + 1] = S("/cast Revenge", {}, "reactive", 4, "after you block, dodge or parry (Defensive Stance)") end
    out[#out + 1] = S("/cast Overpower", {}, "reactive", fury and 6 or 4, "after the target dodges: 5 rage, hard hit (Battle Stance)")
    for _, sl in ipairs(mods) do out[#out + 1] = sl end
    if rend then
      out[#out + 1] = S(REND, { "Rend", "Heroic Strike", "Charge" }, "once", 2,
        "Rend once per target, then one Heroic Strike (the swing it replaces gives no rage), then it waits on Charge")
    else
      out[#out + 1] = S("/cast Heroic Strike", { "Heroic Strike" }, "filler", 2, "the rage left over goes into the next swing")
    end
    b.slots = out
  end
end

-- 7. Warrior Pull key (Gary, 2026-11-29: "make our pull key do exactly
-- that", the researched opener, "plus add shift: if shift is pressed then
-- use the bow or thrown weapon"). One line does the opening: Shift and a
-- ranged weapon on: the shot; else Charge out of combat (Battle Stance
-- first in another stance), Intercept in a fight (from 30). Then, in the
-- fight: Bloodrage, next press Battle Shout (only while it's missing), once
-- per fight. Bloodrage comes after the Charge, not before: in Classic it puts
-- you in combat, and Charge only works out of combat. Battle Shout costs 10
-- rage, which you have after the Charge. Rend comes from the Fight key's
-- first press. Bloodrage is learned at 10 (catalog learn table): below that
-- the line is Battle Shout alone (a castsequence with an unlearned step
-- would wait on it).
local SHOT = "[mod:shift,equipped:Thrown] Throw;[mod:shift,equipped:Bows] Shoot Bow;" ..
  "[mod:shift,equipped:Crossbows] Shoot Crossbow;[mod:shift,equipped:Guns] Shoot Gun;"
local function shout(from)
  local rage = from >= 10
  local seq = rage and "Bloodrage,Battle Shout,Charge" or "Battle Shout,Charge"
  local sl = S("/castsequence [combat,nomod] reset=combat " .. seq, rage and { "Bloodrage", "Battle Shout", "Charge" } or { "Battle Shout", "Charge" },
    "buff", 3, rage and "in the fight: Bloodrage, then Battle Shout while it's missing, once per fight (after the Charge: Bloodrage before it would block it)"
      or "in the fight: Battle Shout while it's missing, once per fight")
  if rage then sl.up = "/cast [combat,nomod] Bloodrage" end
  return sl
end
local function warriorPull(list)
  local out = {}
  for _, b in ipairs(list) do
    local target, charge, intercept
    for _, sl in ipairs(b.slots) do
      local l = sl.line or ""
      if l:find("^/targetenemy") then target = sl
      elseif l:find("Charge", 1, true) then charge = sl
      elseif l:find("Intercept", 1, true) then intercept = sl end
    end
    if charge then
      local function bracket(from)
        local c = copy(charge)
        c.line = "/cast " .. SHOT .. "[nocombat,stance:1] Charge;[nocombat] Battle Stance" .. (intercept and ";Intercept" or "")
        c.spells, c.keep = { "Charge" }, 2
        c.why = "Shift: your equipped ranged weapon (bow, gun, crossbow or thrown); else Charge (Battle Stance first in another stance)"
          .. (intercept and "; in a fight, Intercept to close the gap (Berserker Stance)" or "")
        return { from = from, slots = { target, c, shout(from) } }
      end
      out[#out + 1] = bracket(b.from)
      local nextFrom = list[_ + 1] and list[_ + 1].from or 99
      if b.from < 10 and nextFrom > 10 then out[#out + 1] = bracket(10) end
    else
      out[#out + 1] = b
    end
  end
  for i = #list, 1, -1 do list[i] = nil end
  for i, b in ipairs(out) do list[i] = b end
end

-- 8. Mage Fight key (Gary, 2026-11-30: "research the best rotations for mage,
-- maximize damage and buffs", then "build them"). Sources: Maxroll's Forever
-- mage leveling guide and ConquestCapped's Forever Arcane rotation (both
-- read 2026-11-30). A macro can't see procs or stacks, so:
--   Shift spends the proc you see light up: Arcane Missiles (Missile
--     Barrage), Pyroblast (Heating Up; out of combat it is fire's opener),
--     Ice Lance (Fingers of Frost or a frozen target).
--   Ctrl: the big cooldown, Arcane Power or Combustion; frost: Ice Barrier.
--   Fire Blast on its cooldown (arcane, fire).
--   Arcane: Arcane Blast three times, then Arcane Wrath (guide: Wrath at 3-4
--     stacks), round again; when Wrath is cooling down the sequence waits
--     and the plain Arcane Blast line below casts instead.
-- Lines naming no required spell are left out until the spell is learned.
local function mage(specName, list)
  local arcane, fire = specName == "arcane", specName == "fire"
  for _, b in ipairs(list) do
    local head, nuke, wrath = {}, nil, false
    for _, sl in ipairs(b.slots) do
      local l = sl.line or ""
      if l == "/cast Arcane Wrath" then wrath = true
      elseif sl.kind == "filler" then nuke = sl
      else head[#head + 1] = sl end
    end
    local out = {}
    -- a missing buff before the pull outranks the extras when the macro is full
    for _, sl in ipairs(head) do if sl.kind == "buff" then sl.keep = 3 end out[#out + 1] = sl end
    -- Shift and Ctrl share one line: the arcane key is near 255 characters
    if arcane then
      out[#out + 1] = S("/cast [mod:shift] Arcane Missiles;[mod:ctrl] Arcane Power", {}, "reactive", 4,
        "Shift: Arcane Missiles when Missile Barrage lights up; Ctrl: Arcane Power with your next Arcane Blast (3 min)")
    elseif fire then
      out[#out + 1] = S("/cast [mod:shift][nocombat] Pyroblast;[mod:ctrl] Combustion", {}, "reactive", 4,
        "Shift: Pyroblast when Heating Up is ready, and out of combat it opens the fight; Ctrl: Combustion")
    else
      out[#out + 1] = S("/cast [mod:shift] Ice Lance;[mod:ctrl] Ice Barrier", {}, "reactive", 4,
        "Shift: Ice Lance on a frozen target or when Fingers of Frost lights up; Ctrl: Ice Barrier, a shield")
    end
    if arcane or fire then out[#out + 1] = S("/cast Fire Blast", {}, "cooldown", 5, "on its cooldown (instant)") end
    if wrath then
      out[#out + 1] = S("/castsequence reset=15/target Arcane Blast,Arcane Blast,Arcane Blast,Arcane Wrath", { "Arcane Blast", "Arcane Wrath" },
        "filler", 2, "Arcane Blast three times (stacks), then Arcane Wrath; starts over on a new target or after 15 s (stacks fade at 18 s)")
      out[#out + 1] = S("/cast Arcane Blast", { "Arcane Blast" }, "filler", 2, "while Arcane Wrath is cooling down")
    elseif nuke then
      out[#out + 1] = nuke
    end
    b.slots = out
  end
end

-- 9. Hunter keys (Gary, 2026-12-05: "research the absolute best combat
-- ability cycle for hunters ... also pet fight skill rotations", then "we
-- also need a macro for melee combat range, build them all at once").
-- Sources read 2026-12-05: Method, Icy Veins and Warcraft Tavern Forever BM
-- guides, Warcraft Tavern hunter and pet families, ConquestCapped pet
-- abilities; Khreos's 37 logged fights (the mob reached him in ~7 s: the
-- shots pulled it off the pet; "Target too close" 261 times; Summon Hawk
-- never cast because the Arcane Shot sequence took the shared cooldown).
-- Fight (PvE, Beast Mastery and levelling):
--   * pet first: out of combat a press sends the pet, (boar) Charges, puts
--     Hawk and Hunter's Mark up, and stops; shooting starts once you are in
--     combat (the pet's first hit or the mob's) or with no pet out.
--   * the 255-character limit decides what goes when a key is full: Arcane
--     Shot (spare), Charge, back to Hawk, Alt Sting, then Mark.
--   * Summon Hawk before Arcane Shot (they share a cooldown; guides: keep two
--     hawks, Arcane only with spare), so the Auto Shot sequence parks on
--     Summon Hawk once it is learned; Aimed Shot on cooldown; Bestial Wrath
--     on cooldown (44).
--   * Serpent Sting on Alt only (Method: not worth the mana on ordinary mobs;
--     press Alt on a boss or elite); Shift: Multi-Shot on a pack.
-- Strike (melee range, every spec): the pet Growls the mob back off you,
-- Disengage drops your threat (Forever), Ctrl: Intimidation (35).
-- Pet: Shift: Claw, a focus dump (guides: Bite on autocast, Claw by hand).
-- Pet abilities are left out when the pet out lacks them (FightPlan known()).
local HUNTER_TARGET = S("/targetenemy [noharm][dead]", {}, "target", 1, "picks the nearest enemy when you have none")
local HUNTER_PET = S("/petattack [pet,harm]", {}, "control", 1, "sends the pet at your target every press")
local function hunterFight()
  local hawk = S("/cast [nocombat] !Aspect of the Hawk", {}, "control", 3, "before the pull: Hawk on (left out while Hawk is up)")
  hawk.aura = "Aspect of the Hawk"
  local charge = S("/cast [nocombat] Charge", {}, "pet", 4, "a boar opens with Charge: aggro on the pet at once")
  local mark = S("/cast [nocombat] Hunter's Mark", {}, "control", 4, "before the pull: Hunter's Mark (it doesn't pull the mob)")
  local wait = S("/stopmacro [nocombat,pet]", {}, "control", 1,
    "pet first: no shot until you're in combat (the pet's first hit or the mob's)")
  local wrath = S("/cast Bestial Wrath", {}, "cooldown", 3, "pet burst on cooldown (+50% pet damage, 18 s)")
  local shots = S("/cast [mod:shift]Multi-Shot;Aimed Shot", {}, "cooldown", 2,
    "Aimed Shot on cooldown; Shift: Multi-Shot on a pack (they share the cooldown)")
  local sting = S("/cast [mod:alt] Serpent Sting", {}, "utility", 5, "Alt: Serpent Sting on a boss or elite (not worth the mana on ordinary mobs)")
  local arcane = S("/cast Arcane Shot", {}, "cooldown", 8, "only when Summon Hawk can't be cast (they share the cooldown)")
  local back = S("/cast [combat] !Aspect of the Hawk", {}, "filler", 6, "nothing else ready: back to Hawk after Strike put Monkey up")
  local function head() return { HUNTER_TARGET, HUNTER_PET, hawk, charge, mark, wait } end
  local function with(seq, extra)
    local out = head()
    out[#out + 1] = seq
    for _, sl in ipairs(extra) do out[#out + 1] = sl end
    return out
  end
  local raptor = S("/castsequence reset=target !Auto Shot,Raptor Strike", { "!Auto Shot", "Raptor Strike" }, "once", 1,
    "Auto Shot once, then Raptor Strike when it reaches you (the line waits there: Auto Shot isn't sent again)")
  local arcSeq = S("/castsequence reset=target !Auto Shot,Arcane Shot,Arcane Shot", { "!Auto Shot", "Arcane Shot" }, "once", 1,
    "Auto Shot once, then Arcane Shot on cooldown (the line waits on it, the press goes on)")
  local hawkSeq = S("/castsequence reset=target !Auto Shot,Summon Hawk,Summon Hawk", { "!Auto Shot", "Summon Hawk" }, "once", 1,
    "Auto Shot once, then Summon Hawk on cooldown: two hawks out (Arcane Shot shares its cooldown)")
  return {
    { from = 1, slots = with(raptor, { shots, sting, back }) },
    { from = 6, slots = with(arcSeq, { wrath, shots, sting, back }) },
    { from = 25, slots = with(hawkSeq, { wrath, shots, sting, arcane, back }) },
  }
end

-- Strike: the same lines plus the pet taking the mob back, a threat drop and Intimidation.
local function hunterStrike(list)
  local growl = S("/cast Growl", {}, "pet", 3, "the mob is on you: the pet taunts it back")
  local disengage = S("/cast Disengage", {}, "cooldown", 6, "drops your threat so the mob goes back to the pet")
  for _, b in ipairs(list) do
    local out, added = {}, false
    for _, sl in ipairs(b.slots) do
      local l = sl.line or ""
      if l == "/cast [mod:shift] Wing Clip" then
        sl = S("/cast [mod:shift]Wing Clip;[mod:ctrl]Intimidation", {}, "utility", 5,
          "Shift: Wing Clip (slows it, step back and shoot); Ctrl: Intimidation (pet stuns it, 35)")
      end
      out[#out + 1] = sl
      if l:find("^/petattack") then out[#out + 1] = growl added = true end
      if l == "/cast Raptor Strike" then out[#out + 1] = disengage end
    end
    if not added then
      -- no pet line yet (before 10): the pet line and Growl go after /startattack
      local o2 = {}
      for _, sl in ipairs(out) do
        o2[#o2 + 1] = sl
        if (sl.line or "") == "/startattack" then o2[#o2 + 1] = HUNTER_PET o2[#o2 + 1] = growl end
      end
      out = o2
    end
    b.slots = out
  end
end

local function hunterPet(list)
  for _, b in ipairs(list) do
    for _, sl in ipairs(b.slots) do
      if (sl.line or ""):find("^/cast %[@pet,dead%]") then
        sl.line = "/cast [mod:shift] Claw; " .. sl.line:gsub("^/cast ", "")
        sl.why = "Shift: Claw when the pet's focus bar is full (Bite stays on autocast); " .. (sl.why or "")
      end
    end
  end
end

-- 10. Rogue Strike key: pick, then open (Gary, 2026-12-12: "pickpocket and
-- then backstab that grows with the rogue, and any other abilities that would
-- be cool for opening an attack from stealth"; Stealth itself stays on its own
-- button: the action bar swaps to the stealth bar, where this key sits).
-- Sneaking, one press per step: with no target, the nearest enemy; Pick
-- Pocket; the opener. The opener grows with level and follows the main hand
-- (the keys are rewritten when it changes, HunterFight PLAYER_EQUIPMENT_CHANGED):
-- a dagger opens with Backstab (4), then Ambush (18, the stronger opener from
-- the same spot behind the mob); anything else with Sinister Strike, Garrote
-- (14), then Cheap Shot (26). Learn levels: the catalog's learn table
-- (Warcraft Tavern). Modifiers, each only once the spell is in the spellbook
-- (FightPlan.KnownLine drops the clauses for spells not learned):
--   Shift: open now, no Pick Pocket (beasts have no pockets, and a refused
--          Pick Pocket holds the sequence);
--   Ctrl:  the other opener: Cheap Shot (stun), else Garrote (bleed);
--   Alt:   Sap.
-- From 18 (Gary: "and anything else that should be added as the rogue
-- grows"), before the opener, each once it is in the spellbook: Cold Blood
-- (Assassination, 25: the opener crits) and Premeditation (Subtlety talent:
-- two combo points first). Both are off the global cooldown and cast on the
-- Pick Pocket press, so the opener press gets their effect; they are the
-- first lines to go when the key is full.
-- In combat the key keeps its Kick line; Evasion only with Alt (2026-12-13).
local function rogueOpener(hand, level)
  if hand == "Daggers" then
    if level >= 18 then return "Ambush" elseif level >= 4 then return "Backstab" end
    return "Sinister Strike"
  end
  if level >= 26 then return "Cheap Shot" elseif level >= 14 then return "Garrote" end
  return "Sinister Strike"
end

local function rogueSneak(list)
  local target = S("/targetenemy [noharm][dead]", {}, "target", 1, "no target: the press picks the nearest enemy (Pick Pocket comes on the next press)")
  local cold = S("/cast [stealth,harm,nomod] Cold Blood", {}, "cooldown", 4, "Cold Blood (Assassination): the opener is a sure crit")
  local premed = S("/cast [stealth,harm,nomod] Premeditation", {}, "cooldown", 4, "Premeditation (Subtlety): two combo points before the opener")
  local function sneak(level)
    local out = {}
    if level >= 18 then out[1] = cold out[2] = premed end
    for _, hand in ipairs({ "Daggers", "!Daggers" }) do
      local op = rogueOpener(hand, level)
      local with = hand == "Daggers" and "with a dagger" or "without a dagger"
      local mods = "[mod:shift]" .. op
      for _, alt in ipairs({ "Cheap Shot", "Garrote" }) do
        if alt ~= op then mods = mods .. ";[mod:ctrl]" .. alt end
      end
      mods = mods .. ";[mod:alt]Sap"
      local mod = S("/cast " .. mods, { op }, "opener", 2,
        "Shift: open with " .. op .. " now, no Pick Pocket (beasts have no pockets); Ctrl: Cheap Shot (stun) or Garrote (bleed); Alt: Sap (" .. with .. ")")
      mod.hand = hand
      if level >= 4 then
        local seq = S("/castsequence [stealth,harm,nomod] reset=target Pick Pocket," .. op, { "Pick Pocket", op }, "opener", 1,
          "sneaking with a target: Pick Pocket, then the next press opens with " .. op .. " (" .. with .. ")")
        seq.hand = hand
        out[#out + 1] = mod
        out[#out + 1] = seq
      elseif hand == "Daggers" then
        -- before 4 every weapon opens with Sinister Strike: one line, no hand
        out[#out + 1] = S("/cast [stealth,harm] Sinister Strike", { "Sinister Strike" }, "opener", 1, "sneaking with a target: open with Sinister Strike")
      end
    end
    out[#out + 1] = target
    return out
  end
  -- the combat lines of the newest original bracket at each level
  local function combatAt(level)
    local best
    for _, b in ipairs(list) do if b.from <= level and (not best or b.from > best.from) then best = b end end
    local out = {}
    for _, sl in ipairs(best and best.slots or {}) do
      local l = sl.line or ""
      if l == "/cast [combat] Evasion" then
        -- Gary, 2026-12-13 (the review of Jekkar's keys): Evasion fired on every
        -- press in a fight when Kick couldn't be used, wasting its long cooldown
        sl = S("/cast [combat,mod:alt] Evasion", { "Evasion" }, "cooldown", 5, "Alt in a fight: Evasion, for when you're in trouble")
      elseif l == "/cast [combat] Kick" then
        sl = S("/cast [combat,nomod] Kick", { "Kick" }, "interrupt", 5, "in a fight: Kick (interrupts a spell)")
      end
      if not l:find("Stealth", 1, true) then out[#out + 1] = sl end
    end
    return out
  end
  local levels = { 1, 4, 14, 18, 26 }
  for _, b in ipairs(list) do levels[#levels + 1] = b.from end
  table.sort(levels)
  local out, seen = {}, {}
  for _, lv in ipairs(levels) do
    if not seen[lv] then
      seen[lv] = true
      local slots = sneak(lv)
      for _, sl in ipairs(combatAt(lv)) do slots[#slots + 1] = sl end
      out[#out + 1] = { from = lv, slots = slots }
    end
  end
  return out
end

-- 11. Mage Strike key: Frost Nova on a modifier (Gary, 2026-12-14, the review
-- of Crashdown's keys): it fired first on every press off cooldown, and the
-- Fire Blast or Arcane Explosion of the next press broke the freeze. Now the
-- plain press hits (Fire Blast, then the filler) and the held modifier
-- freezes them so you can step back and cast.
local function mageStrike(list)
  for _, b in ipairs(list) do
    local at
    for i, sl in ipairs(b.slots) do if sl.line == "/cast Frost Nova" then at = i end end
    if at then
      local mod = freeMod(b.slots, { "ctrl", "shift", "alt" })
      local sl = table.remove(b.slots, at)
      if mod then
        local label = mod:sub(1, 1):upper() .. mod:sub(2)
        sl.line = "/cast [mod:" .. mod .. "] Frost Nova"
        sl.kind = "reactive"
        sl.why = label .. ": Frost Nova, freezes them when they reach you (then step back)"
        local first = 1
        for i, x in ipairs(b.slots) do if (x.line or ""):find("^/targetenemy") then first = i + 1 end end
        table.insert(b.slots, first, sl)
      end
    end
  end
end

return function(catalog)
  local n = 0
  for cls, c in pairs(catalog) do
    if type(c) == "table" and c.specs then
      for specName, spec in pairs(c.specs) do
        for modeName, mode in pairs(spec) do
          for key, list in pairs(mode.brackets or {}) do
            local r = resolve(list)
            for _, b in ipairs(r) do fixBracket(cls, key, b) end
            if key == "heal" and HEAL[cls] then r = resolve(HEAL[cls]) end
            gated(cls, key, r)
            if cls == "WARRIOR" and key == "melee" then warrior(specName, r) end
            if cls == "WARRIOR" and key == "ranged" then warriorPull(r) end
            if cls == "MAGE" and key == "ranged" and modeName == "pve" then mage(specName, r) end
            if cls == "MAGE" and key == "melee" then mageStrike(r) end
            if cls == "ROGUE" and key == "utility" then r = rogueSneak(r) end
            if cls == "HUNTER" and modeName == "pve" then
              if key == "ranged" and specName == "bm" then r = hunterFight() end
              if key == "melee" then hunterStrike(r) end
              if key == "pet" then hunterPet(r) end
            end
            if cls == "WARRIOR" and key == "react" then
              for _, b in ipairs(r) do
                local has = false
                for _, sl in ipairs(b.slots) do if (sl.line or ""):find("Battle Shout", 1, true) then has = true end end
                if not has then b.slots[#b.slots + 1] = S("/cast [mod:alt] Battle Shout", {}, "utility", 6, "Alt: Battle Shout (3 minutes)") end
              end
            end
            mode.brackets[key] = compress(r)
            n = n + 1
          end
        end
      end
      -- a hunter under 10 talent points plays the Beast Mastery keys
      -- (the research had no levelling hunter keys: the old built-in order ran)
      if cls == "HUNTER" and c.specs.bm then c.specs.levelling = { pve = c.specs.bm.pve } end
    end
  end
  return n
end
