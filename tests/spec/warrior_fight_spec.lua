-- Warrior Fight key (Gary, 2026-11-28: "the best damage all the way through,
-- rage to the best of its ability"; tools/fight_plan_fixes.lua section 6).
-- Spells and talents are test data.
local T, mock = ...

local function sp(list)
  local out = {}
  for i, n in ipairs(list) do out[i] = { name = n, id = 9000 + i } end
  return out
end
local function points(n) return { { name = "t", tier = 1, column = 1, rank = n, max = n } } end
local function trees(a, f, p)
  return { { name = "Arms", talents = points(a) }, { name = "Fury", talents = points(f) }, { name = "Protection", talents = points(p) } }
end

local function warrior(level, spells, talents)
  local game = mock.new({ class = "WARRIOR", level = level, race = "Orc" })
  game.spells = sp(spells)
  game.talents = talents
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(3)
  return game, ns, ns.HunterFight
end

local function before(body, a, b)
  local x, y = body:find(a, 1, true), body:find(b, 1, true)
  return x and y and x < y
end

local L4 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance", "Throw", "Shoot Bow" }
local L12 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance", "Thunder Clap", "Hamstring", "Bloodrage", "Overpower" }
local L24 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance", "Thunder Clap", "Hamstring", "Bloodrage",
  "Overpower", "Victory Rush", "Cleave", "Execute", "Throw", "Shoot Bow" }

T.describe("warrior fight key", function()
  T.it("level 4: Charge, then Rend and one Heroic Strike per target (parks on Charge)", function()
    local _, ns, F = warrior(4, L4)
    local f = F:Body("ranged")
    T.contains(f, "/castsequence reset=combat/target Rend,Heroic Strike,Charge")
    T.ok(not f:find("Rend,Heroic Strike,Heroic", 1, true), "Heroic Strike no longer pushes Rend round again")
    T.ok(not f:find("\n/cast Heroic Strike", 1, true), "no Heroic Strike on every press: " .. f)
    T.ok(not f:find("Victory Rush", 1, true), "not learned yet: left out")
    T.ok(#f <= 255)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 24: free and gated hits first, Bloodrage in combat, Rend last; Battle Shout on Strike's Alt, not Fight", function()
    local _, ns, F = warrior(24, L24)
    local f = F:Body("ranged")
    T.contains(f, "/cast [combat] Bloodrage", f)
    T.contains(F:Body("melee"), "/cast [mod:alt] Battle Shout")
    T.ok(not f:find("Battle Shout", 1, true), "Pull and Strike cast it: " .. f)
    T.ok(before(f, "Victory Rush", "Execute"), f)
    T.ok(before(f, "Execute", "Overpower"), f)
    T.ok(before(f, "Overpower", "Rend,Heroic Strike,Charge"), f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("Shift: Heroic Strike now, on the first cast line", function()
    local _, ns, F = warrior(24, L24)
    local f = F:Body("ranged")
    T.contains(f, "/cast [mod:shift] Heroic Strike;[nocombat] Charge")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 12: Overpower is in the one key", function()
    local _, _, F = warrior(12, L12)
    local f = F:Body("ranged")
    T.ok(before(f, "Overpower", "Rend,"), f)
  end)

  T.it("level 40 arms: Mortal Strike above Overpower; fits 255", function()
    local spells = { "Mortal Strike" }
    for _, n in ipairs(L24) do spells[#spells + 1] = n end
    local _, ns, F = warrior(40, spells, trees(31, 5, 5))
    local f = F:Body("ranged")
    T.ok(before(f, "Mortal Strike", "Overpower"), f)
    T.ok(before(f, "Execute", "Mortal Strike"), f)
    T.contains(f, "Rend,Heroic Strike,Charge")
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 40 fury: Bloodthirst and Whirlwind; Rend and Heroic Strike stay", function()
    local spells = { "Bloodthirst", "Whirlwind", "Berserker Stance", "Intercept" }
    for _, n in ipairs(L24) do spells[#spells + 1] = n end
    local _, ns, F = warrior(40, spells, trees(5, 31, 5))
    local f = F:Body("ranged")
    T.ok(before(f, "Bloodthirst", "Whirlwind"), f)
    T.ok(before(f, "Victory Rush", "Whirlwind"), f)
    T.contains(f, "Rend,Heroic Strike,Charge")
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("a mob that can't bleed: Heroic Strike once per target, no Rend", function()
    local game, ns, F = warrior(24, L24)
    game.env.Outrider_DataMobRes = { mobs = { [700] = { mech = 16384 } }, spells = {} }
    game.units = game.units or {}
    game.units.target = { guid = "Creature-0-1-2-3-700-0000ABCD", name = "Living Stone", canAttack = true }
    game:fire("PLAYER_TARGET_CHANGED")
    game:advance(3)
    local f = F:Body("ranged")
    T.ok(not f:find("Rend", 1, true), f)
    T.contains(f, "/castsequence reset=combat/target Heroic Strike,Charge")
    T.contains(ns.Loadout.Describe(ns.Loadout:Profile(700, 24)), "can't bleed")
    T.eq(#ns.Errors.list, 0)
  end)
end)

T.describe("warrior pull key", function()
  T.it("one opening line: Shift shot, else Charge; then Bloodrage and Battle Shout once per fight", function()
    local _, ns, F = warrior(24, L24)
    local p = F:Body("pull")
    T.contains(p, "/cast [mod:shift,equipped:Thrown] Throw;[mod:shift,equipped:Bows] Shoot Bow;[nocombat,stance:1] Charge;[nocombat] Battle Stance")
    T.ok(not p:find("Shoot Gun", 1, true), "an unlearned shot drops out")
    T.contains(p, "/castsequence [combat,nomod] reset=combat Bloodrage,Battle Shout,Charge")
    T.ok(before(p, "Charge;", "Bloodrage"), "Bloodrage after Charge (before it, it would block it): " .. p)
    T.ok(not p:find("Rend", 1, true), "Rend comes from the Fight key")
    T.ok(#p <= 255, #p .. " characters: " .. p)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("Battle Shout already up: Bloodrage alone", function()
    local _, ns, F = warrior(24, L24)
    ns.HunterFight.AuraOn = function(n) return n == "Battle Shout" end
    local p = F:Body("pull")
    T.ok(not p:find("Battle Shout", 1, true), p)
    T.contains(p, "/cast [combat,nomod] Bloodrage")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 4 (no Bloodrage yet): Battle Shout alone in the sequence", function()
    local _, ns, F = warrior(4, L4)
    local p = F:Body("pull")
    T.contains(p, "/castsequence [combat,nomod] reset=combat Battle Shout,Charge")
    T.ok(not p:find("Bloodrage", 1, true), p)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 1 (no Charge yet): the shot without Shift, as before", function()
    local _, ns, F = warrior(1, { "Battle Shout", "Heroic Strike", "Throw" })
    local p = F:Body("pull")
    T.contains(p, "[equipped:Thrown] Throw")
    T.ok(not p:find("mod:shift", 1, true), p)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 30 arms: Intercept in a fight, every shot type known, still under 255", function()
    local spells = { "Mortal Strike", "Intercept", "Berserker Stance", "Shoot Gun", "Shoot Crossbow" }
    for _, n in ipairs(L24) do spells[#spells + 1] = n end
    local game, ns, F = warrior(30, spells, trees(21, 5, 0))
    game.items = game.items or {}
    game.items[2504] = { name = "Worn Shortbow", itemType = "Weapon", itemSubType = "Bows", equipLoc = "INVTYPE_RANGED" }
    local p = F:Body("pull")
    T.contains(p, "[mod:shift,equipped:Bows] Shoot Bow;[nocombat", "only the shot for the bow you have on: " .. p)
    T.ok(not p:find("Throw", 1, true), p)
    T.contains(p, "[nocombat] Battle Stance;Intercept", p)
    T.contains(p, "Bloodrage,Battle Shout,Charge")
    T.ok(#p <= 255, #p .. " characters: " .. p)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("no ranged weapon on: no Shift shot, Charge stays", function()
    local game, ns, F = warrior(24, L24)
    game.noRanged = true
    local p = F:Body("pull")
    T.ok(not p:find("mod:shift", 1, true), p)
    T.contains(p, "/cast [nocombat,stance:1] Charge;[nocombat] Battle Stance")
    T.eq(#ns.Errors.list, 0)
  end)
end)
