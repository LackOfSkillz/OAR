-- Info bar (gap analysis 2026-11-17).
local T, mock = ...

local function start(opts)
  local game = mock.new(opts or { class = "HUNTER", level = 20 })
  local ns = game:loadAddon()
  game:login()
  return game, ns, ns.InfoBar
end

T.describe("info bar", function()
  T.it("shows gold, bags, durability, ammo, XP with rested, clock and latency", function()
    local game, ns, M = start()
    game.money = 123456
    game.durability = { [1] = { 10, 100 }, [5] = { 100, 100 } }
    game.xp, game.xpMax, game.rested = 500, 1000, 250
    game.latency = 87
    T.contains(M:Text("gold"), "UI-GoldIcon") T.contains(M:Text("gold"), "12")
    T.contains(M:Text("dura"), "%")
    T.contains(M:Text("xp"), "+25% rested")
    T.contains(M:Text("net"), "87 ms")
    T.ok(M:Text("clock"))
    T.contains(M:Text("layer"), "Layer —")
    T.ok(M.frame and M.frame:IsShown())
    M:Update()
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("durability warns on the worst item", function()
    local game, ns, M = start()
    game.durability = { [1] = { 5, 100 }, [5] = { 100, 100 }, [7] = { 100, 100 } }
    local all, low = M.Durability()
    T.ok(all > 60)
    T.eq(math.floor(low), 5)
    T.contains(M:Text("dura"), "|cffff5050")
  end)

  T.it("parts switch off; the whole bar switches off; no ammo for non-hunters", function()
    local game, ns, M = start({ class = "MAGE", level = 20 })
    T.eq(M:Text("ammo"), nil)
    M:Settings().gold = false
    T.eq(M:Text("gold"), nil)
    game:slash("bar off")
    T.ok(not M.frame:IsShown())
    game:slash("bar on")
    T.ok(M.frame:IsShown())
  end)

  T.it("clicks open pages and bags; tooltips build", function()
    local game, ns, M = start()
    M:Click("bags")
    T.eq(game.bagsToggled, 1)
    M:Click("gold")
    T.eq(ns.Hub.current, "money")
    local lines = {}
    local tt = { AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. b end }
    for _, id in ipairs(M.ORDER) do M:Tip(id, tt) end
    T.ok(#lines > 8)
    T.eq(#ns.Errors.list, 0)
  end)
end)

T.describe("info bar level bar and moving (2026-12-09)", function()
  local function xpPart(M)
    for _, b in ipairs(M.frame.segs) do if b.id == "xp" then return b end end
  end

  T.it("shows the level, the bar and infinity with no XP coming in", function()
    local game, ns, M = start()
    game.xp, game.xpMax, game.rested = 780, 1000, 0
    M:TrackXP(game.time or 0)
    M:Update()
    local b = xpPart(M)
    T.ok(b:IsShown())
    T.eq(b.lv:GetText(), "Lv 20")
    T.eq(b.pct:GetText(), "78.0%")
    T.contains(b.eta:GetText(), "Level 21 in " .. M.INFINITY)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("works out the time to level from the last 10 minutes", function()
    local game, ns, M = start()
    game.xp, game.xpMax = 0, 3000
    M.pace = nil
    M:TrackXP(0)
    for i = 1, 10 do
      game.xp = i * 150
      M:TrackXP(i * 60)
    end
    -- 1500 XP in 600 s; 1500 left: about 10 minutes
    local eta, sum, secs = M:ETA(600)
    T.eq(sum, 1500)
    T.eq(math.floor(secs + 0.5), 600)
    T.eq(eta, "Level 21 in 10 min")
    -- 11 minutes later nothing is left in the window
    eta = M:ETA(600 + 660)
    T.eq(eta, "Level 21 in " .. M.INFINITY)
  end)

  T.it("a level-up counts the rest of the old bar", function()
    local game, ns, M = start()
    game.xp, game.xpMax, game.player.level = 900, 1000, 20
    M.pace = nil
    M:TrackXP(0)
    game.player.level, game.xp, game.xpMax = 21, 100, 1200
    M:TrackXP(30)
    T.eq(M.pace.gains[1].xp, 200)
  end)

  T.it("the grip moves the bar and right-click puts it back", function()
    local game, ns, M = start()
    local g = M.frame.grip
    T.ok(g)
    M.frame:ClearAllPoints()
    M.frame:SetPoint("CENTER", UIParent, "CENTER", 100, 50)
    g:GetScript("OnDragStop")(g)
    T.eq(M:Settings().point[1], "CENTER")
    g:GetScript("OnClick")(g, "RightButton")
    T.eq(M:Settings().point, nil)
  end)

  T.it("XP hidden in combat is counted once readable; the bar keeps the last numbers (bug 2026-12-09)", function()
    local game, ns, M = start()
    game.xp, game.xpMax = 0, 3000
    M.pace = nil
    game.clock = 1000
    M:TrackXP(game.clock)
    game.xp = 300
    game.clock = 1060
    M:TrackXP(game.clock)                         -- fight 1, readable
    T.eq(#M.pace.gains, 1)
    M:Update()
    local real = 600
    game.xp = { __secret = true }         -- fight 2: the kill lands while XP is secret
    game.clock = 1120
    M:TrackXP(game.clock)
    T.eq(#M.pace.gains, 1, "nothing counted from a secret read")
    M:Update()                            -- the bar still shows the last good numbers
    local b
    for _, s in ipairs(M.frame.segs) do if s.id == "xp" then b = s end end
    T.ok(b:IsShown())
    T.eq(b.pct:GetText(), "10.0%")
    game.clock = 1130
    game.xp = real                        -- combat over: the 1-second refresh catches up
    M:Update()
    T.eq(#M.pace.gains, 2)
    T.eq(M.pace.gains[2].xp, 300)
    local eta = M:ETA(1150)
    T.ok(not eta:find(M.INFINITY, 1, true), eta)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("formats times", function()
    local _, _, M = start()
    T.eq(M.FormatTime(30), "under a minute")
    T.eq(M.FormatTime(25 * 60), "25 min")
    T.eq(M.FormatTime(3900), "1h 05m")
    T.eq(M.FormatTime(nil), M.INFINITY)
  end)
end)
