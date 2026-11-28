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

local L4 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance" }
local L12 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance", "Thunder Clap", "Hamstring", "Bloodrage", "Overpower" }
local L24 = { "Battle Shout", "Heroic Strike", "Charge", "Rend", "Battle Stance", "Thunder Clap", "Hamstring", "Bloodrage",
  "Overpower", "Victory Rush", "Cleave", "Execute" }

T.describe("warrior fight key", function()
  T.it("level 4: Charge, Rend once per target (parks on Charge), Heroic Strike with what's left", function()
    local _, ns, F = warrior(4, L4)
    local f = F:Body("ranged")
    T.contains(f, "/castsequence reset=combat/target Rend,Charge")
    T.ok(not f:find("Rend,Heroic", 1, true), "Heroic Strike no longer pushes Rend round again")
    T.ok(before(f, "Rend,Charge", "/cast Heroic Strike"), "Heroic Strike last: " .. f)
    T.ok(not f:find("Victory Rush", 1, true), "not learned yet: left out")
    T.ok(#f <= 255)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 24: free and gated hits first, Bloodrage in combat, Rend, then Heroic Strike; Battle Shout on Strike's Alt", function()
    local _, ns, F = warrior(24, L24)
    local f = F:Body("ranged")
    T.contains(f, "/cast [combat] Bloodrage")
    T.contains(F:Body("melee"), "/cast [mod:alt] Battle Shout")
    T.ok(before(f, "Victory Rush", "Execute"), f)
    T.ok(before(f, "Execute", "Overpower"), f)
    T.ok(before(f, "Overpower", "Rend,Charge"), f)
    T.ok(before(f, "Rend,Charge", "/cast Heroic Strike"), f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 12: Overpower is in the one key", function()
    local _, _, F = warrior(12, L12)
    local f = F:Body("ranged")
    T.ok(before(f, "Overpower", "Rend,Charge"), f)
  end)

  T.it("level 40 arms: Mortal Strike above Overpower; fits 255 (Bloodrage gives way first)", function()
    local spells = { "Mortal Strike" }
    for _, n in ipairs(L24) do spells[#spells + 1] = n end
    local _, ns, F = warrior(40, spells, trees(31, 5, 5))
    local f = F:Body("ranged")
    T.ok(before(f, "Mortal Strike", "Overpower"), f)
    T.ok(before(f, "Execute", "Mortal Strike"), f)
    T.contains(f, "Rend,Charge")
    T.contains(f, "/cast Heroic Strike")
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
    T.contains(f, "Rend,Charge")
    T.contains(f, "/cast Heroic Strike")
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("a mob that can't bleed: no Rend line", function()
    local game, ns, F = warrior(24, L24)
    game.env.Outrider_DataMobRes = { mobs = { [700] = { mech = 16384 } }, spells = {} }
    game.units = game.units or {}
    game.units.target = { guid = "Creature-0-1-2-3-700-0000ABCD", name = "Living Stone", canAttack = true }
    game:fire("PLAYER_TARGET_CHANGED")
    game:advance(3)
    local f = F:Body("ranged")
    T.ok(not f:find("Rend", 1, true), f)
    T.contains(f, "/cast Heroic Strike")
    T.contains(ns.Loadout.Describe(ns.Loadout:Profile(700, 24)), "can't bleed")
    T.eq(#ns.Errors.list, 0)
  end)
end)
