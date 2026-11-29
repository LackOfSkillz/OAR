-- Gathering run (Modules/GatherRun.lua): a loop round every node you can
-- gather in the zone; the arrow moves on at each stop. Points are test data.
local T, mock = ...

local function session(prof, skill)
  local game = mock.new({ mapID = 1412, x = 0.10, y = 0.10 })
  game.prof = prof and { name = prof, skill = skill or 50, max = 75, line = 1, recipes = {} }
  game.base.Outrider_DataNodes = { source = "test", maps = { [1412] = {
    { "Peacebloom", "herb", { 0.20, 0.20, 0.80, 0.20, 0.80, 0.80, 0.20, 0.80, 0.201, 0.201 } },
    { "Copper Vein", "ore", { 0.50, 0.50, 0.55, 0.55 } },
  } } }
  rawset(game.env, "Outrider_DataNodes", game.base.Outrider_DataNodes)
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(2)
  if prof == "Herbalism" then ns.db.char.professions.Herbalism = { skill = skill or 50, max = 75, recipes = {} } end
  return game, ns
end

T.describe("gathering run", function()
  T.it("the loop: nearest stop first, no crossing legs, close spots merged", function()
    local _, ns = session("Herbalism")
    local G = ns.GatherRun
    -- a square visited in a crossing order (1,3,2,4) is fixed to go round it
    local stops = { { 0, 0 }, { 1, 1 }, { 1, 0 }, { 0, 1 } }
    local order, total = G.Tour(stops, 100, 100, 0, 0)
    T.eq(#order, 4)
    T.eq(math.floor(total + 0.5), 400, "round the square, not across it")
    local merged = G.Merge({ { 0.2, 0.2, "A" }, { 0.201, 0.201, "A" }, { 0.5, 0.5, "B" } }, 1000, 1000, 25)
    T.eq(#merged, 2)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("an herbalist's run: herbs only, starts at the nearest, moves on when you arrive and loops", function()
    local _, ns = session("Herbalism")
    local G = ns.GatherRun
    local ok, run = G:Start()
    T.ok(ok, tostring(run))
    T.eq(run.kind, "herb")
    T.eq(#run.stops, 4, "five spots, two of them merged; no ore")
    T.eq(run.stops[1].x, 0.20, "nearest to you first")
    local w = ns.Waypoints.current
    T.ok(w and w.opts and w.opts.gather, "the arrow points at stop 1")
    T.contains(w.title, "Herb run 1/4")
    for i = 2, 4 do
      ns.Waypoints:Clear("arrived")
      T.eq(G.run.i, i)
      T.contains(ns.Waypoints.current.title, "Herb run " .. i .. "/4")
    end
    ns.Waypoints:Clear("arrived")
    T.eq(G.run.i, 1, "back to the first: it's a loop")
    T.eq(G.run.laps, 1)
    T.ok(G.bar and G.bar:IsShown(), "the run bar is up")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("Stop, another destination, or no profession end it", function()
    local _, ns = session("Herbalism")
    local G = ns.GatherRun
    G:Start()
    G:Stop("test")
    T.eq(G.run, nil)
    T.eq(ns.Waypoints.current, nil, "the arrow is cleared")
    G:Start()
    ns.Waypoints:Set(1412, 0.5, 0.5, "Trainer")
    T.eq(G.run, nil, "picking a trainer ends the run")
    T.eq(ns.Waypoints.current.title, "Trainer")
    local _, ns2 = session(nil)
    local ok, why = ns2.GatherRun:Start()
    T.ok(not ok)
    T.contains(why, "Herbalism or Mining")
    local _, ns3 = session("Mining")
    local ok3, run3 = ns3.GatherRun:Start()
    T.ok(ok3)
    T.eq(run3.kind, "ore")
    T.eq(#run3.stops, 2)
    T.ok(not ns3.GatherRun:Start("herb"), "a miner can't start an herb run")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("a run carries on after a reload", function()
    local game, ns = session("Herbalism")
    ns.GatherRun:Start()
    ns.Waypoints:Clear("arrived")
    local saved = ns.db.char.modules and ns.GatherRun:Settings().run
    T.ok(saved and saved.i == 2)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("/ride gather and /ride gather stop", function()
    local game, ns = session("Herbalism")
    game:slash("gather")
    T.ok(ns.GatherRun.run)
    game:slash("gather skip")
    T.eq(ns.GatherRun.run.i, 2)
    game:slash("gather stop")
    T.eq(ns.GatherRun.run, nil)
    T.eq(#ns.Errors.list, 0)
  end)
end)
