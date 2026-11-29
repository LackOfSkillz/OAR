-- Modules/GatherRun.lua
-- Gathering run (Gary, 2026-11-29: "the most efficient path in any zone to
-- collect either ore or herbs ... a circular run around all the nodes. When
-- you reach one node it points automatically to the next node. It should keep
-- going until I dismiss the run").
--
-- Start it from an herb or ore pin's card ("Gather run") or /ride gather
-- [herb|ore]. The stops are this zone's spawn points you can gather (the node
-- pack and the nodes you found, NodePack/LootLog: herbs for an herbalist up to
-- your skill, ore for a miner), close spots merged into one stop. The loop is
-- the shortest round trip we can work out: nearest stop first, then the
-- 2-opt fix (swap any two legs that cross) until nothing shortens it, in
-- yards on this map. The arrow points at one stop at a time; arriving
-- (Waypoints' own arrival check) points it at the next, round and round, until
-- you press Stop on the run bar, type /ride gather stop, or pick another
-- destination. Advice only: the arrow points, you walk and gather.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("GatherRun", {
  title = "Gathering run: a loop round every herb or ore node in the zone",
  phase = "P5",
  order = 79,
  defaults = { point = nil, run = nil },
})
ns.GatherRun = M

M.MERGE = 25      -- yards: spawn points closer than this are one stop
M.MAX_STOPS = 120 -- a bigger zone list is merged wider until it fits (keeps the loop maths quick)
M.LABEL = { herb = "Herb run", ore = "Mining run" }

-- ------------------------------------------------------------- the loop (pure)
-- pts = { {x, y, name}, ... } in map fractions; w, h = map size in yards.
local function dist(a, b, w, h)
  local dx, dy = (a[1] - b[1]) * w, (a[2] - b[2]) * h
  return math.sqrt(dx * dx + dy * dy)
end
M.Dist = dist

-- Close spots become one stop (the first one's place, names joined once).
function M.Merge(pts, w, h, radius)
  local out = {}
  for _, p in ipairs(pts) do
    local near
    for _, q in ipairs(out) do
      if dist(p, q, w, h) < radius then near = q break end
    end
    if near then
      near.n = near.n + 1
      if p[3] and not near.names[p[3]] then near.names[p[3]] = true near[3] = near[3] and (near[3] .. ", " .. p[3]) or p[3] end
    else
      out[#out + 1] = { p[1], p[2], p[3], n = 1, names = p[3] and { [p[3]] = true } or {} }
    end
  end
  return out
end

-- Round trip through every stop, starting at the one nearest (sx, sy).
-- Returns the ordered stops and the loop length in yards.
function M.Tour(stops, w, h, sx, sy)
  local n = #stops
  if n == 0 then return {}, 0 end
  local start, bd = 1, nil
  if sx and sy then
    for i, s in ipairs(stops) do
      local d = dist(s, { sx, sy }, w, h)
      if not bd or d < bd then start, bd = i, d end
    end
  end
  -- nearest neighbour
  local used, order = { [start] = true }, { stops[start] }
  for _ = 2, n do
    local last, best, bdist = order[#order], nil, nil
    for i, s in ipairs(stops) do
      if not used[i] then
        local d = dist(last, s, w, h)
        if not bdist or d < bdist then best, bdist = i, d end
      end
    end
    used[best] = true
    order[#order + 1] = stops[best]
  end
  -- 2-opt on the closed loop: reverse order[i..j] when that shortens it
  if n >= 4 then
    local improved, passes = true, 0
    while improved and passes < 20 do
      improved, passes = false, passes + 1
      for i = 2, n - 1 do
        for j = i + 1, n do
          local a, b = order[i - 1], order[i]
          local c, d = order[j], order[j % n + 1]
          local delta = dist(a, c, w, h) + dist(b, d, w, h) - dist(a, b, w, h) - dist(c, d, w, h)
          if delta < -0.01 then
            local lo, hi = i, j
            while lo < hi do order[lo], order[hi] = order[hi], order[lo] lo, hi = lo + 1, hi - 1 end
            improved = true
          end
        end
      end
    end
  end
  local total = 0
  for i = 1, n do total = total + dist(order[i], order[i % n + 1], w, h) end
  return order, total
end

-- ------------------------------------------------------------- what to gather
-- The kind this character gathers: the one asked for, else the only one known
-- (an herbalist and miner gets herbs first; /ride gather ore for ore).
function M:KindFor(asked)
  local kinds = ns.NodePack and ns.NodePack:Kinds() or {}
  if asked == "herb" or asked == "ore" then return kinds[asked] and asked or nil, kinds end
  if kinds.herb then return "herb", kinds end
  if kinds.ore then return "ore", kinds end
  return nil, kinds
end

-- The spawn points of one kind on one map, for this character.
function M:Points(mapID, kind)
  local pts = {}
  if ns.NodePack then
    for _, node in ipairs(ns.NodePack:For(mapID)) do
      if node.kind == kind then
        local p = node.points
        for i = 1, #p - 1, 2 do pts[#pts + 1] = { p[i], p[i + 1], node.name } end
      end
    end
  end
  if ns.LootLog and ns.LootLog.GatherableFor then
    for _, n in ipairs(ns.LootLog:GatherableFor(mapID)) do
      if n.kind == kind and n.x and n.y then pts[#pts + 1] = { n.x, n.y, n.name } end
    end
  end
  return pts
end

-- Builds the loop for this map. Returns run or nil, why.
function M:Build(mapID, kind, px, py)
  local w, h = ns.Waypoints.MapSize(mapID)
  if not w then w, h = 1000, 1000 end -- no map size: still a sensible order
  local pts = self:Points(mapID, kind)
  if #pts == 0 then return nil, "no " .. (kind == "herb" and "herbs" or "ore") .. " you can gather on this map" end
  local radius = M.MERGE
  local stops = M.Merge(pts, w, h, radius)
  while #stops > M.MAX_STOPS do
    radius = radius * 1.5
    stops = M.Merge(pts, w, h, radius)
  end
  local order, total = M.Tour(stops, w, h, px, py)
  local list = {}
  for i, s in ipairs(order) do list[i] = { x = s[1], y = s[2], name = s[3], n = s.n } end
  return { mapID = mapID, kind = kind, stops = list, i = 1, yards = math.floor(total + 0.5), points = #pts }
end

-- ------------------------------------------------------------- running it
function M:Start(kind, mapID)
  local k = self:KindFor(kind)
  if not k then
    return false, kind and ("you don't have " .. (kind == "herb" and "Herbalism" or "Mining")) or "learn Herbalism or Mining first"
  end
  local pmap, px, py = C.PlayerPosition("player")
  mapID = mapID or pmap
  if not mapID then return false, "no map position here" end
  if mapID ~= pmap then px, py = nil, nil end
  local run, why = self:Build(mapID, k, px, py)
  if not run then return false, why end
  if ns.Journey and ns.Journey.goal then ns.Journey:Stop("gathering run") end -- one guide at a time
  self.run = run
  self:Settings().run = run
  self:Info("%s on map %d: %d stops from %d spawn points, loop %d yards", M.LABEL[k], mapID, #run.stops, run.points, run.yards)
  self:Point()
  self:ShowBar()
  return true, run
end

function M:Point()
  local run = self.run
  if not run then return end
  local s = run.stops[run.i]
  local title = string.format("%s %d/%d: %s", M.LABEL[run.kind], run.i, #run.stops, tostring(s.name or run.kind))
  self.setting = true
  ns.Waypoints:Set(run.mapID, s.x, s.y, title, { gather = true })
  self.setting = nil
  self:UpdateBar()
end

-- On to the next stop (wraps round: the run is a loop).
function M:Next(why)
  local run = self.run
  if not run then return end
  run.i = run.i % #run.stops + 1
  if run.i == 1 then
    run.laps = (run.laps or 0) + 1
    self:Info("gathering run: lap %d done", run.laps)
  end
  self:Debug("gathering run: next stop %d (%s)", run.i, tostring(why))
  self:Point()
end

-- A node you just found (gathered or moused over, LootLog OTR_NODE_FOUND)
-- joins the running loop where it adds the fewest yards (Gary, 2026-11-29:
-- "I'm finding a ton that's not in our db, be sure they get added"). A spot
-- already within MERGE yards of a stop is that stop. Every new node is saved
-- by LootLog either way, so the next run you start has it too.
function M:AddFound(n)
  local run = self.run
  if not (run and n and n.mapID == run.mapID and n.kind == run.kind and n.x and n.y) then return false end
  local w, h = ns.Waypoints.MapSize(run.mapID)
  if not w then w, h = 1000, 1000 end
  local p = { n.x, n.y }
  local stops = run.stops
  for _, s in ipairs(stops) do
    if dist(p, { s.x, s.y }, w, h) < M.MERGE then return false end
  end
  local best, cost = 1, nil
  for i = 1, #stops do
    local a, b = stops[i], stops[i % #stops + 1]
    local c = dist({ a.x, a.y }, p, w, h) + dist(p, { b.x, b.y }, w, h) - dist({ a.x, a.y }, { b.x, b.y }, w, h)
    if not cost or c < cost then best, cost = i, c end
  end
  -- after stop `best`; the stop you're heading to keeps its place in the order
  table.insert(stops, best + 1, { x = n.x, y = n.y, name = n.name, n = 1, found = true })
  if best + 1 <= run.i then run.i = run.i + 1 end
  run.yards = math.floor((run.yards or 0) + (cost or 0) + 0.5)
  run.added = (run.added or 0) + 1
  self:Info("gathering run: new %s %s added as stop %d of %d", n.kind, tostring(n.name), best + 1, #stops)
  self:UpdateBar()
  -- the arrow's title shows "i/total": refresh it without moving the arrow on
  local cur = ns.Waypoints.current
  if cur and cur.opts and cur.opts.gather then self:Point() end
  return true
end

function M:Stop(why)
  if not self.run then return end
  self:Info("gathering run stopped (%s) at stop %d of %d", tostring(why), self.run.i, #self.run.stops)
  self.run = nil
  self:Settings().run = nil
  local w = ns.Waypoints.current
  if w and w.opts and w.opts.gather then ns.Waypoints:Clear("gathering run stopped", true) end
  if self.bar then self.bar:Hide() end
end

-- ------------------------------------------------------------- the run bar
function M:ShowBar()
  if not self.bar then
    local f = CreateFrame("Frame", "Outrider_GatherRun", UIParent, "BackdropTemplate")
    f:SetSize(260, 46)
    f:SetFrameStrata("MEDIUM")
    local pt = self:Settings().point
    if type(pt) == "table" then f:SetPoint(pt[1], UIParent, pt[1], pt[2], pt[3]) else f:SetPoint("TOP", UIParent, "TOP", 0, -120) end
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
      f:SetBackdropColor(0, 0, 0, 0.6)
      f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.7)
    end
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(fr) fr:StartMoving() end)
    f:SetScript("OnDragStop", function(fr)
      fr:StopMovingOrSizing()
      local p, _, _, x, y = fr:GetPoint()
      M:Settings().point = { p, x, y }
    end)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", 8, -6)
    f.text:SetPoint("RIGHT", -8, 0)
    f.text:SetJustifyH("LEFT")
    if f.text.SetWordWrap then f.text:SetWordWrap(false) end
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", 8, -24)
    f.sub:SetJustifyH("LEFT")
    f.skip = ns.UI:Button(f, "Skip", 50, function() M:Next("skipped") end)
    f.skip:SetPoint("BOTTOMRIGHT", -60, 5)
    ns.UI.Tip(f.skip, "Skip", "Point at the next stop now (this one is picked or someone is on it).")
    f.stop = ns.UI:Button(f, "Stop", 50, function() M:Stop("stop button") end)
    f.stop:SetPoint("BOTTOMRIGHT", -6, 5)
    ns.UI.Tip(f.stop, "Stop", "End the gathering run and clear the arrow.")
    self.bar = f
  end
  self.bar:Show()
  self:UpdateBar()
end

function M:UpdateBar()
  local f, run = self.bar, self.run
  if not (f and run) then return end
  local s = run.stops[run.i]
  f.text:SetText(string.format("%s: stop %d of %d, %s", M.LABEL[run.kind], run.i, #run.stops, tostring(s.name or run.kind)))
  f.sub:SetText(string.format("loop %d yards%s%s", run.yards or 0, run.laps and (", lap " .. (run.laps + 1)) or "",
    run.added and (", " .. run.added .. " new found on the way") or ""))
end

-- ------------------------------------------------------------- events
function M:OnEnable()
  -- arrived at a stop: point at the next one
  self:On("OTR_WAYPOINT_CLEARED", function(mod, _, w, why)
    if mod.run and why == "arrived" and w and w.opts and w.opts.gather then mod:Next("arrived") end
  end)
  -- a node you found yourself joins the loop now
  self:On("OTR_NODE_FOUND", function(mod, _, n) if mod.run then mod:AddFound(n) end end)
  -- you picked another destination (a trainer, a quest, a map pin): the run ends
  self:On("OTR_WAYPOINT_SET", function(mod, _, w)
    if mod.run and not mod.setting and not (w and w.opts and w.opts.gather) then mod:Stop("another destination") end
  end)
  -- a run from before the /reload or logout carries on where it was
  local saved = self:Settings().run
  if not self.run and type(saved) == "table" and type(saved.stops) == "table" and #saved.stops > 0 and saved.mapID then
    self.run = saved
    if saved.i > #saved.stops then saved.i = 1 end
    self:Info("gathering run carries on after the reload (stop %d of %d)", saved.i, #saved.stops)
    ns.Throttle("gatherrun", 2, function() if M.run then M:Point() M:ShowBar() end end)
  end
end

function M:OnDisable()
  ns.ThrottleCancel("gatherrun")
  if self.bar then self.bar:Hide() end
end

function M:Activity()
  local r = self.run
  if not r then return "no gathering run (click an herb or ore pin, then Gather run)" end
  return string.format("%s on map %d: stop %d of %d, loop %d yards", M.LABEL[r.kind], r.mapID, r.i, #r.stops, r.yards or 0)
end

ns.AddCommand("gather", "[herb|ore] | skip | stop  a loop round every node you can gather in this zone; the arrow moves on at each stop", function(arg)
  arg = (arg or ""):lower()
  if arg == "stop" then M:Stop("command") ns.Print("Gathering run stopped") return end
  if arg == "skip" then if M.run then M:Next("command") end return end
  local ok, res = M:Start(arg ~= "" and arg or nil)
  if not ok then ns.Print("Gathering run: %s", tostring(res)) return end
  ns.Print("%s: %d stops, about %d yards round", M.LABEL[res.kind], #res.stops, res.yards)
end)
