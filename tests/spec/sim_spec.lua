-- The practice sim (Modules/SimCore.lua engine, Modules/Sim.lua page).
-- Spells and stats are test data.
local T, mock = ...

local function session(class)
  local game = mock.new({ class = class or "MAGE", level = 20 })
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(2)
  return game, ns
end

local BOLT = { name = "Frostbolt", avg = 100, cast = 2.5, cd = 0, cost = 50 }
local BLAST = { name = "Fire Blast", avg = 80, cast = 0, cd = 8, cost = 40 }
local NOVA = { name = "Arcane Explosion", avg = 40, cast = 0, cd = 0, cost = 60, aoe = true }
local DOT = { name = "Corruption", avg = 90, dot = 18, cast = 0, cd = 0, cost = 30 }
local HEAL = { name = "Lesser Heal", avg = 300, cast = 1.5, cd = 0, cost = 40, heal = true }

local function player(extra)
  local p = { hp = 1000, mana = 1000, level = 20, crit = 0, armor = 0, dodge = 0, parry = 0 }
  for k, v in pairs(extra or {}) do p[k] = v end
  return p
end

T.describe("practice sim engine", function()
  T.it("a cast lands when it finishes; the GCD and cooldowns hold the next press", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ mode = "damage", spells = { BOLT, BLAST }, player = player() })
    T.ok(S.Press(st, 1))
    T.eq(st.units[1].hp, S.DUMMY_HP, "nothing until the cast ends")
    local ok, why = S.Press(st, 2)
    T.ok(not ok and why == "casting", why)
    S.Tick(st, 2.5)
    T.eq(st.units[1].hp, S.DUMMY_HP - 100)
    T.ok(S.Press(st, 2))
    T.eq(st.units[1].hp, S.DUMMY_HP - 180)
    ok, why = S.Press(st, 1)
    T.eq(why, "gcd")
    S.Tick(st, 1.5)
    ok, why = S.Press(st, 2)
    T.eq(why, "cooldown")
    T.eq(st.player.power, 1000 - 90, "mana spent")
  end)

  T.it("mana runs out unless it's infinite", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ spells = { NOVA }, player = player({ mana = 100 }) })
    T.ok(S.Press(st, 1))
    S.Tick(st, 1.5)
    local ok, why = S.Press(st, 1)
    T.eq(why, "power")
    st = S.New({ spells = { NOVA }, infinite = true, player = player({ mana = 100 }) })
    for _ = 1, 5 do T.ok(S.Press(st, 1)) S.Tick(st, 1.5) end
  end)

  T.it("an area spell hits all five dummies; a dot ticks every 3 s", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ dummies = 5, spells = { NOVA, DOT }, player = player() })
    T.eq(#st.units, 5)
    S.Press(st, 1)
    for _, u in ipairs(st.units) do T.eq(u.hp, S.DUMMY_HP - 40) end
    S.Tick(st, 1.5)
    S.Press(st, 2)
    S.Tick(st, 18)
    T.eq(st.units[1].hp, S.DUMMY_HP - 40 - 90, "the whole dot on the target")
    T.eq(st.units[2].hp, S.DUMMY_HP - 40, "only on the target")
    local r = S.Result(st)
    T.eq(r.rows[1].name, "Arcane Explosion", "5 x 40 beats one dot")
    T.eq(r.rows[2].amount, 90)
    T.ok(r.dps > 0)
  end)

  T.it("Tab moves to the next living dummy; the fight ends at the time limit", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ dummies = 5, length = 30, spells = { BLAST }, player = player() })
    T.eq(S.NextTarget(st), 2)
    st.units[3].hp = 0
    T.eq(S.NextTarget(st), 4, "skips the dead one")
    S.Start(st)
    S.Tick(st, 31)
    T.ok(st.done and st.why == "time")
    local ok, why = S.Press(st, 1)
    T.eq(why, "stopped")
  end)

  T.it("tank: armor cuts the hits, dodge avoids some, and you can die", function()
    local _, ns = session()
    local S = ns.SimCore
    T.near = T.near or function(a, b, eps, msg) T.ok(math.abs(a - b) <= eps, (msg or "") .. tostring(a)) end
    T.near(S.ArmorCut(1000, 20), 1000 / (1000 + 400 + 1700), 1e-9)
    T.eq(S.ArmorCut(1e9, 20), S.ARMOR_CAP)
    local bare = S.New({ mode = "tank", dummies = 5, length = 120, spells = {}, player = player() })
    S.Start(bare)
    S.Tick(bare, 120)
    T.ok(bare.done and bare.why == "you died", bare.why)
    local tough = S.New({ mode = "tank", dummies = 1, length = 10, spells = {}, player = player({ armor = 3000, dodge = 30 }) })
    S.Start(tough)
    S.Tick(tough, 10)
    T.ok(tough.player.hp > 0)
    T.ok(tough.taken < 5 * 50, "armor took its share: " .. tough.taken)
  end)

  T.it("healing: the party takes damage, heals land on the target, overheal counted", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ mode = "heal", spells = { HEAL, BLAST }, player = player() })
    T.eq(#st.units, 5)
    T.eq(st.units[1].name, "Tank")
    local ok, why = S.Press(st, 2)
    T.eq(why, "target", "no damage spells in the healing test")
    S.Start(st)
    S.Tick(st, 3)
    T.ok(st.units[1].hp < st.units[1].max, "the tank is hurt")
    S.SetTarget(st, 1)
    T.ok(S.Press(st, 1))
    S.Tick(st, 1.5)
    T.ok(st.healed > 0)
    local r = S.Result(st)
    T.ok(r.hps > 0)
    T.contains(ns.Sim.Report(r), "healing per second")
  end)

  T.it("quick run plays a whole fight with the bar order", function()
    local _, ns = session()
    local S = ns.SimCore
    local st = S.New({ length = 60, spells = { BLAST, BOLT }, player = player({ crit = 0.2, mana = 5000 }) })
    S.AutoRun(st, { 1, 2 })
    T.ok(st.done)
    local r = S.Result(st)
    T.ok(r.dps > 40 and r.dps < 100, r.dps)
    T.ok(r.rows[1].casts > 5)
    local same = S.AutoRun(S.New({ length = 60, spells = { BLAST, BOLT }, player = player({ crit = 0.2, mana = 5000 }) }), { 1, 2 })
    T.eq(S.Result(same).damage, r.damage, "the same seed gives the same fight")
    T.ok(S.IsAoe("Deals 20 damage to all enemies within 10 yards") and not S.IsAoe("Deals 20 damage"))
  end)
end)

T.describe("practice sim page", function()
  T.it("builds, starts with Enter, presses with keys, and resets", function()
    local game, ns = session()
    ns.Hub:Toggle()
    ns.Hub:ShowTab("sim")
    local M = ns.Sim
    T.ok(M.page and M.arena, "page built")
    -- a bar of test spells
    M.bar = { { name = "Fire Blast", avg = 80, cast = 0, cd = 8, cost = 40 } }
    M.player = { hp = 900, mana = 500, level = 20, crit = 0 }
    M:Reset()
    M:Key(M.arena, "ENTER")
    T.ok(M.fight.running)
    M:Key(M.arena, "1")
    T.eq(M.fight.units[1].hp, ns.SimCore.DUMMY_HP - 80)
    M:Key(M.arena, "R")
    T.eq(M.fight.units[1].hp, ns.SimCore.DUMMY_HP)
    M:QuickRun()
    T.ok(M.fight.done)
    T.contains(M.result:GetText() or "", "damage per second")
    T.eq(#ns.Errors.list, 0, ns.Errors.list[1] and tostring(ns.Errors.list[1].msg))
  end)
end)
