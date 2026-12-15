-- Mage Fight key (Gary, 2026-11-30: "maximize damage and buffs";
-- tools/fight_plan_fixes.lua section 8). Spells and talents are test data.
local T, mock = ...

local function sp(list)
  local out = {}
  for i, n in ipairs(list) do out[i] = { name = n, id = 9100 + i } end
  return out
end
local function points(n) return { { name = "t", tier = 1, column = 1, rank = n, max = n } } end
local function trees(a, f, r)
  return { { name = "Arcane", talents = points(a) }, { name = "Fire", talents = points(f) }, { name = "Frost", talents = points(r) } }
end

local function mage(level, spells, talents, bare)
  local game = mock.new({ class = "MAGE", level = level, race = "Gnome" })
  game.units = game.units or {}
  game.units.player = game.units.player or {}
  -- buffed, as in a fight (bare: buffs missing, as before the first pull)
  game.units.player.auras = not bare and { { name = "Arcane Intellect" }, { name = "Ice Armor" }, { name = "Frost Armor" }, { name = "Mage Armor" } } or nil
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

local BASE = { "Fireball", "Frost Armor", "Arcane Intellect", "Frostbolt", "Fire Blast", "Arcane Missiles", "Polymorph",
  "Frost Nova", "Arcane Explosion", "Evocation", "Scorch", "Counterspell", "Cone of Cold", "Ice Armor" }
local function with(extra)
  local out = {}
  for _, n in ipairs(BASE) do out[#out + 1] = n end
  for _, n in ipairs(extra) do out[#out + 1] = n end
  return out
end

T.describe("mage fight key", function()
  T.it("arcane 30: Missiles on Shift, Arcane Power on Ctrl, Fire Blast, Blast x3 then Wrath, Blast while Wrath cools", function()
    local _, ns, F = mage(30, with({ "Arcane Blast", "Arcane Wrath", "Arcane Power", "Presence of Mind" }), trees(21, 0, 0))
    local f = F:Body("ranged")
    T.contains(f, "/stopmacro [channeling]", f)
    T.contains(f, "/cast [mod:shift] Arcane Missiles;", f)
    T.contains(f, "[mod:ctrl] Arcane Power", f)
    T.contains(f, "/castsequence reset=15/target Arcane Blast,Arcane Blast,Arcane Blast,Arcane Wrath", f)
    T.ok(before(f, "Fire Blast", "/castsequence"), f)
    T.ok(before(f, "Arcane Wrath\n", "/cast Arcane Blast"), "the plain Blast is the fallback, last: " .. f)
    T.ok(not f:find("\n/cast Arcane Wrath", 1, true), "Wrath isn't cast at 0 stacks: " .. f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("arcane, buffs missing before the pull: the buffs stay in, the extras wait", function()
    local _, ns, F = mage(30, with({ "Arcane Blast", "Arcane Wrath", "Arcane Power" }), trees(21, 0, 0), true)
    local f = F:Body("ranged")
    T.contains(f, "Arcane Intellect", f)
    T.contains(f, "Ice Armor", f)
    T.contains(f, "Arcane Blast,Arcane Blast,Arcane Blast,Arcane Wrath", f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("arcane without Arcane Power: the Ctrl line is left out", function()
    local _, ns, F = mage(26, with({ "Arcane Blast", "Arcane Wrath" }), trees(15, 0, 0))
    local f = F:Body("ranged")
    T.ok(not f:find("Arcane Power", 1, true), f)
    T.contains(f, "Arcane Blast,Arcane Blast,Arcane Blast,Arcane Wrath", f)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("fire 30: Pyroblast opens and spends Heating Up on Shift, Combustion on Ctrl, Fire Blast before Fireball", function()
    local _, ns, F = mage(30, with({ "Pyroblast", "Blast Wave", "Combustion" }), trees(0, 21, 0))
    local f = F:Body("ranged")
    T.contains(f, "/cast [mod:shift][nocombat] Pyroblast;", f)
    T.contains(f, "[mod:ctrl] Combustion", f)
    T.ok(before(f, "Fire Blast", "/cast Fireball"), f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("frost 30: Ice Lance on Shift, Ice Barrier on Ctrl, Frostbolt", function()
    local _, ns, F = mage(30, with({ "Ice Lance", "Ice Barrier" }), trees(0, 0, 21))
    local f = F:Body("ranged")
    T.contains(f, "/cast [mod:shift] Ice Lance;", f)
    T.contains(f, "[mod:ctrl] Ice Barrier", f)
    T.contains(f, "/cast Frostbolt", f)
    T.ok(not f:find("Fire Blast", 1, true), "frost keeps its mana for Frostbolt: " .. f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 4, no talents: Frostbolt and the buffs, nothing unlearned", function()
    local _, ns, F = mage(4, { "Fireball", "Frost Armor", "Arcane Intellect", "Frostbolt" })
    local f = F:Body("ranged")
    T.contains(f, "/cast Frostbolt", f)
    T.ok(not f:find("Ice Lance", 1, true) and not f:find("Pyroblast", 1, true) and not f:find("Arcane Power", 1, true), f)
    T.ok(#f <= 255)
    T.eq(#ns.Errors.list, 0)
  end)

  -- Gary, 2026-12-14 (the review of Crashdown's keys)
  T.it("level 14 arcane (Crashdown): Strike freezes only on Ctrl, Fight never swings, the wand Pull keeps shooting", function()
    local game, ns, F = mage(14, { "Fireball", "Frost Armor", "Arcane Intellect", "Frostbolt", "Fire Blast", "Arcane Missiles",
      "Polymorph", "Frost Nova", "Arcane Explosion", "Shoot" }, trees(5, 0, 0))
    local s = F:Body("melee")
    T.contains(s, "/cast [mod:ctrl] Frost Nova", s)
    T.ok(not s:find("\n/cast Frost Nova", 1, true), "no plain Frost Nova: " .. s)
    T.ok(before(s, "Frost Nova", "/cast Fire Blast") and before(s, "/cast Fire Blast", "/cast Arcane Explosion"), s)
    T.ok(not s:find("/startattack", 1, true), "a mage doesn't swing: " .. s)
    local f = F:Body("ranged")
    T.ok(not f:find("/startattack", 1, true), "a mage doesn't swing: " .. f)
    game.items = { [101] = { name = "Greater Magic Wand", equipLoc = "INVTYPE_RANGEDRIGHT", itemSubType = "Wands" } }
    game.worn = { [18] = 101 }
    local p = F:Body("pull")
    T.contains(p, "/cast !Shoot", p)
    T.ok(not p:find("/startattack", 1, true), p)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("under 10 points a mage plays his leading tree (Crashdown: 8 in Arcane), level trees stay on the general keys", function()
    local spells = { "Fireball", "Frost Armor", "Arcane Intellect", "Frostbolt", "Fire Blast", "Arcane Missiles",
      "Polymorph", "Frost Nova", "Arcane Explosion", "Shoot" }
    local _, ns, F = mage(17, spells, trees(8, 0, 0))
    T.eq(ns.FightPlan:Spec(), "arcane")
    local f = F:Body("ranged")
    T.contains(f, "[mod:shift] Arcane Missiles", f)
    T.contains(f, "/cast Fire Blast", f)
    T.contains(f, "/cast Frostbolt", f)
    local _, ns2 = mage(17, spells, trees(3, 3, 0))
    T.eq(ns2.FightPlan:Spec(), "levelling")
    local _, ns3 = mage(17, spells, trees(0, 0, 0))
    T.eq(ns3.FightPlan:Spec(), "levelling")
    T.eq(#ns.Errors.list, 0)
  end)
end)
