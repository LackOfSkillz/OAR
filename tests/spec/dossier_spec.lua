-- Character record (Gary, 2026-12-13). Game data here is test data.
local T, mock = ...

local function start(opts)
  local game = mock.new(opts or { class = "ROGUE", level = 12, race = "Orc" })
  local ns = game:loadAddon()
  game:login()
  return game, ns, ns.Dossier
end

T.describe("character record", function()
  T.it("captures who, stats, gear, bags, quests and the rest without errors", function()
    local game, ns, M = start()
    game.money = 54321
    game.xp, game.xpMax = 400, 4000
    game.items = { [2092] = { name = "Dagger", itemSubType = "Daggers", quality = 1, ilvl = 5 } }
    game.worn = { [16] = 2092 }
    local rec = M:Capture("test")
    T.ok(rec, "a record")
    T.eq(rec.who.level, 12)
    T.eq(rec.who.class, "ROGUE")
    T.eq(rec.who.money, 54321)
    T.eq(rec.who.xp, 400)
    T.eq(rec.gear[16].id, 2092)
    T.eq(rec.gear[16].slot, "Main hand")
    T.ok(type(rec.stats) == "table" and type(rec.stats.primary) == "table")
    T.ok(type(rec.bags) == "table")
    T.ok(type(rec.quests) == "table")
    T.ok(type(rec.completed) == "table")
    T.ok(type(rec.reputation) == "table")
    T.eq(ns.db.char.dossier, rec, "saved per character")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("reads the bags (bug 2026-12-13: the count helper's second value broke tonumber) and names items from their links", function()
    local game, ns, M = start()
    game.bags = { [0] = { [1] = 2589 } }
    local bags = M.Bags()
    T.eq(#bags, 1)
    T.eq(bags[1].id, 2589)
    T.eq(bags[1].count, 5)
    T.eq(bags[1].name, "x", "not loaded: the name from the link")
    -- an item the game hasn't loaded: the name comes from the link
    game.worn = { [1] = 99999 }
    local gear = M.Gear()
    T.eq(gear[1].name, "w")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("waits for the end of a fight", function()
    local game, ns, M = start()
    ns.db.char.dossier = nil
    game.combat = true
    T.eq(M:Capture("test"), nil)
    T.eq(ns.db.char.dossier, nil)
    T.eq(M.pending, "test")
  end)

  T.it("a failing part keeps its last good value and is named", function()
    local game, ns, M = start()
    local first = M:Capture("test")
    T.ok(first.stats)
    local real = M.Stats
    M.Stats = function() error("boom") end
    local rec = M:Capture("test")
    M.Stats = real
    T.eq(rec.stats, first.stats)
    T.eq(rec.failed[1], "Stats")
  end)

  T.it("at most one record a minute, no timer: a change marks it stale, moving after the minute takes it", function()
    local game, ns, M = start()
    local first = ns.db.char.dossier
    T.ok(first, "taken at login")
    game:fire("BAG_UPDATE_DELAYED")
    T.eq(ns.db.char.dossier, first, "inside the minute: not taken again")
    T.eq(M.stale, "bag_update_delayed")
    game.clock = (game.clock or 0) + 61
    game:fire("PLAYER_STARTED_MOVING")
    T.ok(ns.db.char.dossier ~= first, "taken once the minute is up")
    T.eq(M.stale, nil)
  end)

  T.it("reads completed quests from either API", function()
    local game, ns, M = start()
    game.questsDone = { [30] = true, [7] = true, [12] = true, [99] = false }
    T.eq(table.concat(M.Completed(), ","), "7,12,30")
  end)
end)
