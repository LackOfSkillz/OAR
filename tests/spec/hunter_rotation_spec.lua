-- Hunter keys from the 2026-12-05 research (tools/fight_plan_fixes.lua
-- section 9): pet first, Summon Hawk before Arcane Shot, Sting on Alt, the
-- melee key with Growl and Disengage, Claw on the Pet key. Test data only.
local T, mock = ...

local BOW = 2504
local function sp(list)
  local out = {}
  for i, n in ipairs(list) do out[i] = { name = n, id = 9200 + i } end
  return out
end
local function points(n) return { { name = "t", tier = 1, column = 1, rank = n, max = n } } end
local function bm(n) return { { name = "Beast Mastery", talents = points(n) }, { name = "Marksmanship", talents = points(0) }, { name = "Survival", talents = points(0) } } end

local BASE = { "Auto Shot", "Raptor Strike", "Aspect of the Monkey", "Serpent Sting", "Arcane Shot", "Hunter's Mark",
  "Concussive Shot", "Aspect of the Hawk", "Call Pet", "Revive Pet", "Mend Pet", "Wing Clip", "Immolation Trap",
  "Mongoose Bite", "Multi-Shot", "Aimed Shot", "Freezing Trap" }
local function with(extra)
  local out = {}
  for _, n in ipairs(BASE) do out[#out + 1] = n end
  for _, n in ipairs(extra or {}) do out[#out + 1] = n end
  return out
end

-- petBar: the pet's abilities, e.g. { "Bite", "Claw", "Growl" }; Hawk is up
-- (as in the field) unless hawkOff
local function hunter(level, spells, talents, petBar, hawkOff)
  local game = mock.new({ class = "HUNTER", level = level, race = "Orc" })
  game.spells = sp(spells)
  game.items = { [BOW] = { name = "Worn Shortbow", equipLoc = "INVTYPE_RANGED", class = 2, subclass = 2 } }
  game.worn = { [18] = BOW }
  game.talents = talents
  game.units = game.units or {}
  game.units.player = game.units.player or {}
  if not hawkOff then game.units.player.auras = { { name = "Aspect of the Hawk" } } end
  if petBar then
    game.units.pet = { name = "CmdrRaker" }
    game.petActions = { { name = "Attack", token = true }, { name = "Follow", token = true } }
    for _, n in ipairs(petBar) do game.petActions[#game.petActions + 1] = { name = n } end
  end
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

T.describe("hunter keys (2026-12-05 research)", function()
  T.it("level 20 beast mastery: pet first, Mark before the pull, then Auto Shot and Arcane, Aimed on cooldown, Sting on Alt", function()
    local _, ns, F = hunter(20, BASE, bm(11), { "Bite", "Claw", "Growl" })
    local f = F:Body("ranged")
    T.contains(f, "/petattack [pet,harm]", f)
    T.contains(f, "/cast [nocombat] Hunter's Mark", f)
    T.contains(f, "/stopmacro [nocombat,pet]", f)
    T.ok(before(f, "Hunter's Mark", "/stopmacro"), "Mark goes out before the wait: " .. f)
    T.ok(before(f, "/stopmacro", "!Auto Shot"), "no shot before the pet is in: " .. f)
    T.contains(f, "!Auto Shot,Arcane Shot", f)
    T.contains(f, "[mod:shift]Multi-Shot;Aimed Shot", f)
    T.contains(f, "/cast [mod:alt] Serpent Sting", f)
    T.ok(not f:find("Serpent Sting,", 1, true), "Sting is not in the sequence any more: " .. f)
    T.ok(not f:find("Charge", 1, true), "a cat has no Charge: " .. f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("level 25 with Summon Hawk: the sequence parks on Summon Hawk, Arcane only as a spare", function()
    local _, ns, F = hunter(25, with({ "Summon Hawk", "Scorpid Sting" }), bm(16), { "Bite", "Claw", "Growl" })
    local f = F:Body("ranged")
    T.contains(f, "!Auto Shot,Summon Hawk,Summon Hawk", f)
    T.ok(not f:find("!Auto Shot,Arcane Shot", 1, true), "Arcane Shot doesn't take the hawk's cooldown first: " .. f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("a boar opens with Charge; level 44 adds Bestial Wrath and stays within 255", function()
    local _, ns, F = hunter(44, with({ "Summon Hawk", "Rapid Fire", "Bestial Wrath", "Intimidation", "Feign Death" }), bm(31),
      { "Bite", "Charge", "Growl" })
    local f = F:Body("ranged")
    T.contains(f, "/cast [nocombat] Charge", f)
    T.contains(f, "Bestial Wrath", f)
    T.contains(f, "/stopmacro [nocombat,pet]", f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("Hawk off before the pull: Hawk comes first, Mark waits for the next fight (255 characters)", function()
    local _, ns, F = hunter(20, BASE, bm(11), { "Bite", "Claw", "Growl" }, true)
    local f = F:Body("ranged")
    T.contains(f, "/cast [nocombat] !Aspect of the Hawk", f)
    T.contains(f, "Aimed Shot", f)
    T.ok(#f <= 255, #f .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("under 10 talent points the levelling hunter gets the same keys", function()
    local _, ns, F = hunter(20, BASE, bm(3), { "Bite", "Growl" })
    T.eq(ns.FightPlan:Spec(), "levelling")
    local f = F:Body("ranged")
    T.contains(f, "/stopmacro [nocombat,pet]", f)
    T.contains(f, "Aimed Shot", f)
  end)

  T.it("the melee key: the pet Growls the mob back, Wing Clip on Shift, Raptor, trap, Mongoose", function()
    local _, ns, F = hunter(35, with({ "Intimidation", "Disengage" }), bm(21), { "Bite", "Claw", "Growl" })
    local s = F:Body("melee")
    T.contains(s, "/startattack", s)
    T.contains(s, "/cast Growl", s)
    T.ok(before(s, "/cast Growl", "/cast Raptor Strike"), s)
    T.contains(s, "[mod:shift]Wing Clip;[mod:ctrl]Intimidation", s)
    T.contains(s, "/cast Disengage", s)
    T.contains(s, "/cast Raptor Strike", s)
    T.ok(#s <= 255, #s .. " characters")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("no pet out: no pet lines, and the Fight key never waits", function()
    local _, ns, F = hunter(20, BASE, bm(11))
    local s = F:Body("melee")
    T.ok(not s:find("Growl", 1, true), s)
    local f = F:Body("ranged")
    T.contains(f, "!Auto Shot", f)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("the Pet key: Shift Claw for a cat, nothing for a pet without Claw", function()
    local _, _, F = hunter(20, BASE, bm(11), { "Bite", "Claw", "Growl" })
    T.contains(F:Body("pet"), "[mod:shift] Claw;", F:Body("pet"))
    local _, _, F2 = hunter(20, BASE, bm(11), { "Bite", "Growl" })
    T.ok(not F2:Body("pet"):find("Claw", 1, true), F2:Body("pet"))
  end)
end)
