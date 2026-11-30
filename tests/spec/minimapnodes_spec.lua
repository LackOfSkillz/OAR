-- Nodes from Find Herbs / Find Minerals dots (HerbHelper:MinimapScan): the
-- mouse rests on a minimap dot, the game names it in a tooltip, and the spot
-- is worked out from where the cursor is on the minimap. Test data only.
local T, mock = ...

T.near = T.near or function(a, b, eps, msg)
  T.ok(type(a) == "number" and math.abs(a - b) <= eps, (msg or "") .. " got " .. tostring(a) .. " want " .. tostring(b))
end

local function session()
  local game = mock.new({ mapID = 1412, x = 0.50, y = 0.50 })
  game.prof = { name = "Mining", skill = 50, max = 75, line = 1, recipes = {} }
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(2)
  return game, ns
end

local function hover(game, owner, text, cx, cy)
  local tip = game.env.GameTooltip
  tip:SetOwner(owner, "ANCHOR_CURSOR")
  tip:AddLine(text)
  tip:Show()
  rawset(game.env, "GameTooltipTextLeft1", { GetText = function() return text end })
  game.cursorX, game.cursorY = cx, cy
  rawset(game.env.Minimap, "__mouseOver", true)
end

T.describe("nodes from minimap dots", function()
  T.it("the sum: cursor on the minimap back to map coordinates, rotating or not", function()
    local _, ns = session()
    local F = ns.HerbHelper.FromMinimap
    -- half 70 px = 200 yards; 35 px right = 100 yards east on a 1000-yard map
    local x, y = F(35, 0, 70, 200, nil, 1000, 1000, 0.5, 0.5)
    T.near(x, 0.6, 1e-9) T.near(y, 0.5, 1e-9)
    x, y = F(0, 35, 70, 200, nil, 1000, 1000, 0.5, 0.5)
    T.near(y, 0.4, 1e-9, "up the minimap is north: y shrinks")
    -- facing west (pi/2): the top of a rotating minimap is west
    x, y = F(0, 35, 70, 200, math.pi / 2, 1000, 1000, 0.5, 0.5)
    T.near(x, 0.4, 1e-9) T.near(y, 0.5, 1e-9)
    T.eq(F(80, 0, 70, 200, nil, 1000, 1000, 0.5, 0.5), nil, "off the minimap")
  end)

  T.it("a Copper Vein dot becomes a node, then the real spot when you mine it", function()
    local game, ns = session()
    local w, h = ns.Waypoints.MapSize(1412)
    T.ok(w, "the test map has a size")
    hover(game, game.env.Minimap, "Copper Vein", 35, 0)
    ns.HerbHelper:MinimapScan()
    local n = ns.db.global.nodes[#ns.db.global.nodes]
    T.eq(n and n.name, "Copper Vein")
    T.eq(n.kind, "ore")
    T.ok(n.minimap and n.seenOnly)
    T.near(n.x, 0.5 + 100 / w, 1e-6)
    local before = #ns.db.global.nodes
    ns.HerbHelper:MinimapScan()
    T.eq(#ns.db.global.nodes, before, "hovering again doesn't add it twice")
    -- walk there and mine it: the estimate gives way to where you stand
    local real = n.x + 0.002
    game.opts.x, game.opts.y = real, n.y
    ns.LootLog:Node("ore", { { name = "Copper Ore" } })
    T.eq(#ns.db.global.nodes, before, "merged, not a second node")
    T.near(n.x, real, 1e-9)
    T.eq(n.minimap, nil)
    T.ok(n.mmX, "the estimate is kept")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("herb dots too, several names in one tooltip; our own pins and other text skipped", function()
    local game, ns = session()
    local before = #ns.db.global.nodes
    hover(game, game.env.Minimap, "|cffffffffPeacebloom|r\nTin Vein", -35, 0)
    ns.HerbHelper:MinimapScan()
    T.eq(#ns.db.global.nodes, before + 2)
    local pin = game.env.CreateFrame("Button", nil, game.env.Minimap)
    pin.pin = { name = "Silver Vein" }
    hover(game, pin, "Silver Vein", 0, 30)
    ns.HerbHelper:MinimapScan()
    T.eq(#ns.db.global.nodes, before + 2, "an Outrider pin is not a new node")
    hover(game, game.env.Minimap, "Bloodhoof Village", 0, -30)
    ns.HerbHelper:MinimapScan()
    T.eq(#ns.db.global.nodes, before + 2, "a town name is not a node")
    T.eq(#ns.Errors.list, 0)
  end)
end)
