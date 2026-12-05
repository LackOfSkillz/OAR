-- Modules/GPS.lua
-- An on-screen GPS (Gary, 2026-12-04: "I need a gps on my screen"): while any
-- Outrider destination is set (a quest, trainer, trip, gathering run, /ride
-- way...), a small box shows an arrow turning toward it as you turn, the
-- yards left, about how long at your speed, and where it leads. Gone when
-- you arrive or clear it. Read only: player position and facing, nothing
-- sent, nothing pressed. With TomTom as the waypoint owner it steps aside
-- (TomTom draws its own arrow; rule 8).
-- Drag it to move it; right-click clears the destination; /ride gps on|off|reset.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("GPS", {
  title = "GPS arrow on screen",
  phase = "P3",
  order = 52,
  defaults = { on = true },
})
ns.GPS = M

M.RUN = 7          -- yards a second on foot (no speed yet: standing still)
M.NEAR = 30        -- within this many yards the arrow turns green
M.RATE = 0.1       -- seconds between updates while shown

-- Pure: the turn from where you face to the destination, in radians,
-- counter-clockwise (a texture's SetRotation). dNorth/dWest in yards from
-- you; facing as GetPlayerFacing gives it (0 = north, counter-clockwise).
function M.Turn(dNorth, dWest, facing)
  local bearing = math.atan2(dWest, dNorth)
  local t = bearing - facing
  local two = 2 * math.pi
  t = t % two
  if t > math.pi then t = t - two end
  return t
end

-- "2 min", "40 s", "1 h 5 min"
function M.Time(sec)
  if not sec or sec ~= sec or sec < 0 then return nil end
  sec = math.floor(sec + 0.5)
  if sec < 60 then return sec .. " s" end
  local m = math.floor(sec / 60 + 0.5)
  if m < 60 then return m .. " min" end
  return string.format("%d h %d min", math.floor(m / 60), m % 60)
end

-- What the box shows now: { yards, turn (nil: direction unknown), eta, near,
-- other (true: the destination is on another continent) }, or nil.
function M:Reading()
  local W = ns.Waypoints
  local w = W and W.current
  if not w then return nil end
  local dN, dW
  -- same map: map coordinates times the map's size in yards (x east, y
  -- south on every map; the sum MinimapPins uses, checked in game 2026-11-11)
  local mapID, mx, my = C.PlayerPosition("player")
  local mw, mh
  if mapID == w.mapID and mx then mw, mh = W.MapSize(mapID) end
  if mw then
    dN, dW = -(w.y - my) * mh, -(w.x - mx) * mw
  else
    -- another map (a zone border, a city inside its zone): world yards
    if not w.wx then w.continent, w.wx, w.wy = W.WorldPos(w.mapID, w.x, w.y) end
    local inst, px, py = W.PlayerWorldPos()
    if not (w.wx and px) then return { title = w.title, unknown = true } end
    if w.continent and inst and w.continent ~= inst then return { title = w.title, other = true } end
    dN, dW = w.wx - px, w.wy - py
  end
  local yards = math.sqrt(dN * dN + dW * dW)
  local facing = C.Readable(C.Call("GetPlayerFacing"))
  local speed = C.Readable(C.Call("GetUnitSpeed", "player"))
  speed = type(speed) == "number" and speed > 0 and speed or nil
  return {
    title = w.title, yards = yards,
    turn = type(facing) == "number" and M.Turn(dN, dW, facing) or nil,
    eta = yards / (speed or M.RUN), moving = speed ~= nil,
    near = yards <= M.NEAR,
  }
end

function M:Build()
  if self.frame then return self.frame end
  local f = CreateFrame("Button", "Outrider_GPS", UIParent, "BackdropTemplate")
  f:SetSize(150, 104)
  f:SetFrameStrata("MEDIUM")
  local pt = self:Settings().point
  if type(pt) == "table" then f:SetPoint(pt[1], UIParent, pt[1], pt[2], pt[3]) else f:SetPoint("TOP", UIParent, "TOP", 0, -170) end
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0, 0, 0, 0.55)
    f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.7)
  end
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:RegisterForClicks("RightButtonUp")
  f:SetScript("OnDragStart", function(fr) fr:StartMoving() end)
  f:SetScript("OnDragStop", function(fr)
    fr:StopMovingOrSizing()
    local p, _, _, x, y = fr:GetPoint()
    M:Settings().point = { p, x, y }
  end)
  f:SetScript("OnClick", function(_, button)
    if button == "RightButton" and ns.Waypoints then ns.Waypoints:Clear("cleared from the GPS") end
  end)
  f:SetScript("OnEnter", function(fr)
    GameTooltip:SetOwner(fr, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("GPS")
    GameTooltip:AddLine("The arrow turns as you turn: run the way it points.", 1, 1, 1, true)
    GameTooltip:AddLine("Drag to move. Right-click: clear the destination.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.arrow = f:CreateTexture(nil, "ARTWORK")
  f.arrow:SetSize(46, 46)
  f.arrow:SetPoint("TOP", 0, -6)
  f.arrow:SetTexture("Interface\\WorldMap\\WorldMapArrow")
  f.dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.dist:SetPoint("TOP", f.arrow, "BOTTOM", 0, -2)
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOP", f.dist, "BOTTOM", 0, -2)
  f.sub:SetWidth(142)
  if f.sub.SetWordWrap then f.sub:SetWordWrap(false) end
  local acc = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc < M.RATE then return end
    acc = 0
    ns.Safe("GPS:update", M.Paint, M)
  end)
  f:Hide()
  self.frame = f
  return f
end

function M:Paint()
  local f = self.frame
  if not f then return end
  local r = self:Reading()
  if not r then f:Hide() return end
  local title = tostring(r.title or "Destination")
  if r.other or r.unknown then
    f.arrow:Hide()
    f.dist:SetText(r.other and "Another continent" or "Finding the way...")
    f.sub:SetText(title)
    return
  end
  if r.turn and f.arrow.SetRotation then
    f.arrow:SetRotation(r.turn)
    f.arrow:Show()
  else
    f.arrow:Hide()
  end
  if r.near then f.arrow:SetVertexColor(0.4, 1, 0.4) else f.arrow:SetVertexColor(1, 0.82, 0.25) end
  f.dist:SetText(string.format("%d yards", math.floor(r.yards + 0.5)))
  local eta = M.Time(r.eta)
  f.sub:SetText(title .. (eta and ("  |cff8f96a6" .. (r.moving and "" or "~") .. eta .. "|r") or ""))
end

function M:Refresh()
  local W = ns.Waypoints
  local show = self.enabled and self:Settings().on and W and W.current and W.current.backend ~= "tomtom"
  if show then
    self:Build():Show()
    self:Paint()
  elseif self.frame then
    self.frame:Hide()
  end
end

function M:OnEnable()
  self:On("OTR_WAYPOINT_SET", function(mod) mod:Refresh() end)
  self:On("OTR_WAYPOINT_CLEARED", function(mod) mod:Refresh() end)
  self:On("PLAYER_ENTERING_WORLD", function(mod) mod:Refresh() end)
  self:Refresh()
end

function M:OnDisable()
  if self.frame then self.frame:Hide() end
end

function M:Activity()
  local W = ns.Waypoints
  return (W and W.current) and ("pointing to " .. tostring(W.current.title)) or "no destination"
end

ns.AddCommand("gps", "on | off | reset  the arrow on screen that points to your destination", function(arg)
  arg = (arg or ""):lower()
  local s = M:Settings()
  if arg == "off" then s.on = false
  elseif arg == "on" then s.on = true
  elseif arg == "reset" then
    s.point = nil
    if M.frame then M.frame:ClearAllPoints() M.frame:SetPoint("TOP", UIParent, "TOP", 0, -170) end
  end
  M:Refresh()
  ns.Print("GPS %s%s", s.on and "on" or "off",
    (ns.Waypoints and ns.Waypoints.current) and "" or " (it shows when you pick a destination)")
end)
