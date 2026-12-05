-- GPS (Modules/GPS.lua): an arrow on screen toward the destination.
local T, mock = ...

local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6) end

local function session()
  local game = mock.new({ mapID = 1412, x = 0.50, y = 0.50 })
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(2)
  return game, ns
end

T.describe("gps", function()
  T.it("the turn: straight ahead, left, right and behind", function()
    local _, ns = session()
    local G = ns.GPS
    T.ok(near(G.Turn(100, 0, 0), 0), "north, facing north: ahead")
    T.ok(near(G.Turn(0, 100, 0), math.pi / 2), "west, facing north: a quarter turn left")
    T.ok(near(G.Turn(0, -100, 0), -math.pi / 2), "east: a quarter turn right")
    T.ok(near(math.abs(G.Turn(-100, 0, 0)), math.pi), "south: behind")
    T.ok(near(G.Turn(0, 100, math.pi / 2), 0), "west while facing west: ahead")
    T.eq(G.Time(40), "40 s")
    T.eq(G.Time(150), "3 min")
    T.eq(G.Time(3900), "1 h 5 min")
  end)

  T.it("shows with a destination, points the way, hides on arrival or right-click", function()
    local game, ns = session()
    local G = ns.GPS
    T.ok(not (G.frame and G.frame:IsShown()), "nothing to show yet")
    ns.Waypoints:Set(1412, 0.40, 0.50, "Trainer") -- due west on the map
    T.ok(G.frame and G.frame:IsShown(), "up with a destination")
    local r = G:Reading()
    local w = ns.Waypoints.MapSize(1412)
    T.ok(near(r.yards, 0.10 * w, 1e-3), "yards from the map size")
    T.ok(near(r.turn, math.pi / 2), "facing north, the trainer is to the left")
    T.ok(r.eta > 0)
    ns.Waypoints:Clear("arrived")
    T.ok(not G.frame:IsShown(), "gone when you arrive")
    ns.Waypoints:Set(1412, 0.40, 0.50, "Trainer")
    G.frame:GetScript("OnClick")(G.frame, "RightButton")
    T.eq(ns.Waypoints.current, nil, "right-click clears the destination")
    T.ok(not G.frame:IsShown())
    game:slash("gps off")
    ns.Waypoints:Set(1412, 0.40, 0.50, "Trainer")
    T.ok(not G.frame:IsShown(), "/ride gps off hides it")
    T.eq(#ns.Errors.list, 0)
  end)
end)
