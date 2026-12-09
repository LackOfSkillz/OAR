-- Modules/InfoBar.lua
-- A thin info strip (gap analysis 2026-11-17, Titan Panel style): gold, free
-- bag slots, durability, ammo (hunters), XP with rested and quest XP, clock,
-- latency and frame rate. Display only: our own plain frame, never a Blizzard
-- one. Hover a segment for detail; a click opens the matching page (bags open
-- Blizzard's own bags). Drag the grip on its left end to move it; the spot is saved
-- per character. Refreshed once a second for the clock and latency.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("InfoBar", {
  title = "Info bar",
  phase = "P7",
  order = 48,
  defaults = { shown = true, point = nil, flight = true, gold = true, bags = true, dura = true, ammo = true, xp = true, layer = true, clock = true, net = true },
  yieldsTo = { "Titan", "ChocolateBar", "Bazooka" },
})
ns.InfoBar = M

M.ORDER = { "flight", "layer", "gold", "bags", "dura", "ammo", "xp", "clock", "net" }

local function readable(v) return v ~= nil and C.Readable(v) and v or nil end

-- ------------------------------------------------------------------ values
function M.GoldText(copper)
  copper = tonumber(copper) or 0
  if ns.Prices and ns.Prices.Coins then return ns.Prices.Coins(copper) end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then return string.format("|cffffd100%dg|r %ds", g, s) end
  if s > 0 then return string.format("%ds %dc", s, c) end
  return c .. "c"
end

-- free and total general bag slots (profession bags left out)
function M.Bags()
  local free, total = 0, 0
  for bag = 0, 4 do
    local n = tonumber(C.NumSlots(bag)) or 0
    local f, kind = C.Call("C_Container.GetContainerNumFreeSlots", bag)
    if f == nil then f, kind = C.Call("GetContainerNumFreeSlots", bag) end
    if n > 0 and (kind == nil or kind == 0) then
      total = total + n
      free = free + (tonumber(f) or 0)
    end
  end
  return free, total
end

-- lowest durability percent over worn items, and the overall percent
M.DURA_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
function M.Durability()
  local cur, max, low, lowSlot = 0, 0, 100, nil
  for _, slot in ipairs(M.DURA_SLOTS) do
    local a, b = C.Call("GetInventoryItemDurability", slot)
    a, b = tonumber(readable(a)), tonumber(readable(b))
    if a and b and b > 0 then
      cur, max = cur + a, max + b
      local pct = a / b * 100
      if pct < low then low, lowSlot = pct, slot end
    end
  end
  if max == 0 then return nil end
  return cur / max * 100, low, lowSlot
end

function M.Ammo()
  local _, class = C.Call("UnitClass", "player")
  if class ~= "HUNTER" then return nil end
  return tonumber(readable(C.Call("GetInventoryItemCount", "player", 0)))
end

-- XP percent, rested percent, and the XP waiting in finished-or-not quests
function M.XP()
  local level = tonumber(C.Call("UnitLevel", "player")) or 1
  local maxLevel = tonumber(readable(C.Call("GetMaxPlayerLevel"))) or 60
  if level >= maxLevel then return nil end
  local xp, need = tonumber(readable(C.Call("UnitXP", "player"))), tonumber(readable(C.Call("UnitXPMax", "player")))
  if not (xp and need and need > 0) then return nil end
  local rested = tonumber(readable(C.Call("GetXPExhaustion"))) or 0
  local quest, ready = 0, 0
  if ns.QuestExtras and ns.QuestExtras.QuestXP then quest, ready = ns.QuestExtras:QuestXP() end
  return xp / need * 100, rested / need * 100, quest, xp, need, ready
end

function M.Net()
  local _, _, home, world = C.Call("GetNetStats")
  local fps = tonumber(C.Call("GetFramerate"))
  return tonumber(world) or tonumber(home), fps and math.floor(fps + 0.5)
end

-- ------------------------------------------------------------------ level pace
-- Time to the next level from the XP of the last 10 minutes, the same way the
-- pet panel works it out: infinity when nothing came in (in town, AFK).
M.PACE_WINDOW = 600
M.PACE_MIN = 60
M.INFINITY = "\226\136\158"

local function now() return tonumber(C.Call("GetTime")) or 0 end

function M:TrackXP(t)
  local level = tonumber(readable(C.Call("UnitLevel", "player")))
  local xp, max = tonumber(readable(C.Call("UnitXP", "player"))), tonumber(readable(C.Call("UnitXPMax", "player")))
  if not (level and xp and max and max > 0) then
    self.hiddenReads = (self.hiddenReads or 0) + 1
    if self.hiddenReads == 1 then self:Info("XP read came back unreadable (combat?); counted when readable again") end
    return
  end
  local p = self.pace
  if not p then
    self.pace = { since = t, gains = {}, xp = xp, max = max, level = level }
    return
  end
  local gain = 0
  if level > p.level then gain = math.max(0, p.max - p.xp) + xp
  elseif level == p.level and xp > p.xp then gain = xp - p.xp end
  if gain > 0 then p.gains[#p.gains + 1] = { t = t, xp = gain } end
  p.xp, p.max, p.level = xp, max, level
end

-- XP per second over the window (older gains dropped) and the XP in it
function M.Rate(p, t)
  if not p then return 0, 0 end
  local keep, sum = {}, 0
  for _, g in ipairs(p.gains) do
    if t - g.t <= M.PACE_WINDOW then keep[#keep + 1] = g sum = sum + g.xp end
  end
  p.gains = keep
  local span = math.max(M.PACE_MIN, math.min(M.PACE_WINDOW, t - (p.since or t)))
  return sum / span, sum
end

function M.FormatTime(secs)
  if type(secs) ~= "number" or secs ~= secs or secs == math.huge or secs < 0 then return M.INFINITY end
  if secs < 60 then return "under a minute" end
  local mins = math.floor(secs / 60 + 0.5)
  if mins < 60 then return mins .. " min" end
  local h = math.floor(mins / 60)
  if h >= 100 then return "100+ hours" end
  return string.format("%dh %02dm", h, mins % 60)
end

-- "Level 35 in 25 min", "Level 35 in (infinity)"; the XP of the window second
-- The XP numbers can come back unreadable in combat (secret values; the
-- session tracker saw the same, 2026-11-19). Bug 2026-12-09: the bar then
-- skipped those kills and the time to level stopped moving. Now the last good
-- numbers stay on the bar, and the 1-second refresh samples XP again, so a
-- kill read as secret is counted as soon as the numbers are readable.
function M:LevelState()
  local pct, rested, quest, xp, need, ready = M.XP()
  local level = tonumber(readable(C.Call("UnitLevel", "player")))
  if pct then
    self.lastLevel = { pct = pct, rested = rested, quest = quest, xp = xp, need = need, ready = ready, level = level }
    return self.lastLevel
  end
  local maxLevel = tonumber(readable(C.Call("GetMaxPlayerLevel"))) or 60
  if level and level >= maxLevel then self.lastLevel = nil end
  return self.lastLevel
end

function M:ETA(t)
  local st = self:LevelState()
  if not st then return nil end
  local xp, need = st.xp, st.need
  if self.pace and self.pace.level == st.level and self.pace.xp > xp then xp = self.pace.xp end
  local level = st.level or 1
  local rate, sum = M.Rate(self.pace, t or now())
  if rate <= 0 then return string.format("Level %d in %s", level + 1, M.INFINITY), 0, nil end
  local secs = (need - xp) / rate
  return string.format("Level %d in %s", level + 1, M.FormatTime(secs)), sum, secs
end

-- text for each segment (nil hides it)
function M:Text(id)
  local s = self:Settings()
  if s[id] == false then return nil end
  if id == "flight" then
    local F = ns.FlightTimes
    if not (F and F.flight) then return nil end
    local left, to = F:Remaining()
    return left and string.format("|cff7fbfffLanding in %s|r", F.Clock(left)) or string.format("|cff7fbfffFlying to %s|r", tostring(to or "?"))
  end
  if id == "layer" then
    local layers = ns.Layers
    if not (layers and layers.enabled) or C.Call("IsInInstance") or layers.hidden then return nil end
    local id, _, label = layers:Current()
    if not id then return "|cff8f96a6Layer —|r" end
    return label
  end
  if id == "gold" then return M.GoldText(C.Call("GetMoney")) end
  if id == "bags" then
    local free, total = M.Bags()
    if total == 0 then return nil end
    local col = free <= 2 and "|cffff5050" or free <= 6 and "|cffffd100" or "|cffffffff"
    return string.format("Bags %s%d|r/%d", col, free, total)
  end
  if id == "dura" then
    local all, low = M.Durability()
    if not all then return nil end
    local col = low < 20 and "|cffff5050" or low < 50 and "|cffffd100" or "|cffffffff"
    return string.format("Durability %s%d%%|r", col, math.floor(math.min(all, low + 30) + 0.5))
  end
  if id == "ammo" then
    local n = M.Ammo()
    if not n then return nil end
    local col = n < 50 and "|cffff5050" or n < 200 and "|cffffd100" or "|cffffffff"
    return string.format("Ammo %s%d|r", col, n)
  end
  if id == "xp" then
    -- the level and the bar carry the percent; this is what sits beside them
    local st = self:LevelState()
    if not st then return nil end
    local rested, quest, need, ready = st.rested, st.quest, st.need, st.ready
    local t = {}
    if rested > 0 then t[#t + 1] = string.format("|cff7fbfff+%d%% rested|r", math.floor(rested + 0.5)) end
    if ready > 0 then t[#t + 1] = string.format("|cff7fff7f+%d%% ready|r", math.floor(ready / need * 100 + 0.5))
    elseif quest > 0 then t[#t + 1] = string.format("|cffaaaaaa+%d%% in log|r", math.floor(quest / need * 100 + 0.5)) end
    return table.concat(t, "  ")
  end
  if id == "clock" then return date("%H:%M") end
  if id == "net" then
    local ms, fps = M.Net()
    if not ms then return nil end
    return string.format("%d ms  %s fps", ms, tostring(fps or "?"))
  end
end

-- the honest durability number shown: the worst item matters most, so the
-- strip shows the lower of overall and (worst + 30)

function M:Tip(id, tt)
  if id == "flight" then
    local F = ns.FlightTimes
    tt:AddLine("Flight", 1, 0.82, 0)
    if F and F.flight then
      tt:AddLine(string.format("%s to %s", F.flight.from, F.flight.to), 1, 1, 1, true)
      local left = F:Remaining()
      tt:AddLine(left and ("Landing in " .. F.Clock(left)) or "First time on this flight: Outrider times it now.", 0.6, 0.6, 0.6, true)
    end
  elseif id == "layer" then
    tt:AddLine("Current layer", 1, 0.82, 0)
    local layers = ns.Layers
    if layers and layers.enabled then
      local id, conf, label = layers:Current()
      if id then
        tt:AddLine(string.format("%s (zone UID %d, %.0f%% confidence)", label, id, conf * 100), 1, 1, 1)
      else
        tt:AddLine("Unknown: observing nearby creatures.", 0.7, 0.7, 0.7)
      end
      local mapID = C.PlayerPosition("player")
      local history = layers:History(mapID, 8)
      if #history > 0 then tt:AddLine("Recently observed on this map:", 1, 0.82, 0) end
      for _, h in ipairs(history) do
        local age = math.max(0, time() - (tonumber(h.at) or time()))
        tt:AddDoubleLine(layers.Label(h.id), ns.Ago(age), 1, 1, 1, 0.7, 0.7, 0.7)
      end
    end
  elseif id == "gold" then
    tt:AddLine("Gold", 1, 0.82, 0)
    local total, n = 0, 0
    for key, inv in pairs(ns.db.global.inventory or {}) do
      if type(inv) == "table" and tonumber(inv.money) then
        total, n = total + inv.money, n + 1
        tt:AddDoubleLine(key, M.GoldText(inv.money), 1, 1, 1, 1, 1, 1)
      end
    end
    if n > 1 then tt:AddDoubleLine("All characters", M.GoldText(total), 1, 0.82, 0, 1, 0.82, 0) end
    tt:AddLine("Click: the Money page.", 0.6, 0.6, 0.6)
  elseif id == "bags" then
    local free, total = M.Bags()
    tt:AddLine("Bags", 1, 0.82, 0)
    tt:AddLine(string.format("%d free of %d (profession bags not counted).", free, total), 1, 1, 1, true)
    tt:AddLine("Click: open your bags.", 0.6, 0.6, 0.6)
  elseif id == "dura" then
    local all, low, slot = M.Durability()
    tt:AddLine("Durability", 1, 0.82, 0)
    if all then
      tt:AddLine(string.format("Overall %d%%, worst item %d%%.", math.floor(all + 0.5), math.floor(low + 0.5)), 1, 1, 1, true)
      local link = slot and C.Call("GetInventoryItemLink", "player", slot)
      if link then tt:AddLine("Worst: " .. link, 1, 1, 1, true) end
    end
    tt:AddLine("Click: Errands (where to repair).", 0.6, 0.6, 0.6)
  elseif id == "ammo" then
    tt:AddLine("Ammo", 1, 0.82, 0)
    tt:AddLine(tostring(M.Ammo() or "?") .. " in your quiver and bags.", 1, 1, 1, true)
  elseif id == "xp" then
    local pct, rested, quest, xp, need, ready = M.XP()
    tt:AddLine("Experience", 1, 0.82, 0)
    if pct then
      tt:AddLine(string.format("%d / %d (%.1f%%)", xp, need, pct), 1, 1, 1)
      if rested > 0 then tt:AddLine(string.format("Rested: %d%% of a level (double XP from kills)", math.floor(rested + 0.5)), 0.5, 0.75, 1, true) end
      tt:AddLine(string.format("Quest XP: %d ready to turn in, %d in whole log", ready, quest), 0.5, 1, 0.5, true)
      if ready > 0 then
        tt:AddLine(xp + ready >= need and "Ready quests should get you at least to the next level." or
          string.format("Ready quests would put you at %.1f%% of this level.", (xp + ready) / need * 100), 0.5, 1, 0.5, true)
      end
      local _, sum, secs = M:ETA()
      if secs then
        tt:AddLine(string.format("Last 10 minutes: %d XP, next level in about %s.", sum, M.FormatTime(secs)), 1, 1, 1, true)
      else
        tt:AddLine("No XP in the last 10 minutes: the time to level shows once you gain some.", 0.7, 0.7, 0.7, true)
      end
      local pace = ns.QuestExtras and ns.QuestExtras:Pace()
      if pace then
        tt:AddLine(string.format("Session: +%d XP (since login/reload)", pace.gained or 0), 1, 1, 1)
        if pace.perHour then
          tt:AddLine(string.format("Active pace: %d XP/hour", math.floor(pace.perHour + 0.5)), 1, 1, 1)
        end
      end
      local items
      if ns.QuestExtras and ns.QuestExtras.QuestXP then
        local _, _, rows = ns.QuestExtras:QuestXP()
        items = rows
      end
      if items then
        local shown = 0
        for _, q in ipairs(items) do
          if q.ready and shown < 12 then
            tt:AddDoubleLine(q.title, tostring(q.xp) .. " XP", 0.7, 1, 0.7, 0.7, 1, 0.7)
            shown = shown + 1
          end
        end
      end
    end
    tt:AddLine("Click: What now?", 0.6, 0.6, 0.6)
  elseif id == "clock" then
    tt:AddLine("Time", 1, 0.82, 0)
    tt:AddLine("Your computer's time. Server time: " .. date("%H:%M", C.ServerTime and C.ServerTime() or time()), 1, 1, 1, true)
  elseif id == "net" then
    local ms, fps = M.Net()
    tt:AddLine("Connection", 1, 0.82, 0)
    tt:AddLine(string.format("Latency %s ms, %s frames a second.", tostring(ms or "?"), tostring(fps or "?")), 1, 1, 1, true)
  end
end

local function openPage(id)
  local hub = ns.Hub
  local f = hub:Build()
  f:Show()
  hub:ShowTab(id)
end

function M:Click(id)
  if id == "gold" then openPage("money")
  elseif id == "bags" then
    local toggle = C.Resolve("ToggleAllBags") or C.Resolve("OpenAllBags")
    if type(toggle) == "function" then pcall(toggle) end
  elseif id == "dura" then openPage("errands")
  elseif id == "xp" then openPage("whatnow")
  end
end

-- ------------------------------------------------------------------ frame
-- Look: a dark strip with a gold hairline, thin dividers between parts, and
-- the level as a real bar (purple XP, blue rested, green quests ready).
-- Move: drag the grip on the left (or Shift-drag anywhere); right-click the
-- grip to put the bar back at the top. The spot is saved per character.
M.H = 22
M.BAR_W = 120
M.BAR_H = 10

local function saveSpot(f)
  f:StopMovingOrSizing()
  local point, _, rel, x, y = f:GetPoint(1)
  M:Settings().point = { point, rel, x, y }
end

local function tex(parent, layer, r, g, b, a)
  local t = parent:CreateTexture(nil, layer)
  t:SetColorTexture(r, g, b, a or 1)
  return t
end

function M:BuildGrip(f)
  local g = CreateFrame("Button", nil, f)
  g:SetSize(14, M.H)
  g:SetPoint("LEFT", f, "LEFT", 0, 0)
  g:RegisterForDrag("LeftButton")
  g:RegisterForClicks("RightButtonUp")
  for row = 0, 2 do
    for col = 0, 1 do
      local d = tex(g, "ARTWORK", 0.56, 0.59, 0.65, 0.9)
      d:SetSize(2, 2)
      d:SetPoint("CENTER", g, "CENTER", col * 4 - 2, (1 - row) * 4)
    end
  end
  g:SetScript("OnDragStart", function() f:StartMoving() end)
  g:SetScript("OnDragStop", function() saveSpot(f) end)
  g:SetScript("OnClick", function() M:Settings().point = nil M:Place() end)
  g:SetScript("OnEnter", function(self)
    local tt = rawget(_G, "GameTooltip")
    if not tt then return end
    tt:SetOwner(self, "ANCHOR_BOTTOM")
    tt:AddLine("Info bar", 1, 0.82, 0)
    tt:AddLine("Drag to move it anywhere.", 1, 1, 1)
    tt:AddLine("Right-click: back to the top of the screen.", 0.6, 0.6, 0.6)
    tt:Show()
  end)
  g:SetScript("OnLeave", function() local tt = rawget(_G, "GameTooltip") if tt then tt:Hide() end end)
  f.grip = g
end

-- the level bar inside the XP part
function M:BuildLevel(b)
  local UI = ns.UI
  b.lv = UI.Text(b, "small", "gold")
  b.lv:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.track = tex(b, "BACKGROUND", 0, 0, 0, 0.6)
  b.track:SetSize(M.BAR_W, M.BAR_H)
  b.edge = tex(b, "BORDER", 0.149, 0.169, 0.212, 1)
  b.edge:SetPoint("TOPLEFT", b.track, "TOPLEFT", -1, 1)
  b.edge:SetPoint("BOTTOMRIGHT", b.track, "BOTTOMRIGHT", 1, -1)
  b.edge:SetDrawLayer("BACKGROUND", -1)
  b.ready = tex(b, "ARTWORK", 0.35, 0.80, 0.35, 0.55)
  b.rested = tex(b, "ARTWORK", 0.30, 0.55, 1.00, 0.55)
  b.rested:SetDrawLayer("ARTWORK", 1)
  b.fill = tex(b, "ARTWORK", 0.58, 0.35, 0.85, 1)
  b.fill:SetDrawLayer("ARTWORK", 2)
  for _, t in ipairs({ b.ready, b.rested, b.fill }) do t:SetHeight(M.BAR_H) end
  b.pct = UI.Text(b, "small", "text")
  b.pct:SetPoint("CENTER", b.track, "CENTER", 0, 0)
  b.eta = b:CreateFontString(nil, "OVERLAY")
  if not pcall(b.eta.SetFont, b.eta, "Fonts\\ARIALN.TTF", 13, "") then b.eta = UI.Text(b, "small", "text") end
  b.eta:SetTextColor(0.85, 0.87, 0.9)
end

function M:Build()
  if self.frame then return self.frame end
  local UI, Theme = ns.UI, ns.Theme
  local f = CreateFrame("Frame", "Outrider_InfoBar", UIParent, Theme:BackdropTemplate())
  f:SetHeight(M.H)
  f:SetFrameStrata("MEDIUM")
  Theme:ApplyPanel(f, "bg", "border")
  if f.SetBackdropColor then f:SetBackdropColor(0.04, 0.045, 0.06, 0.92) end
  local line = tex(f, "BORDER", 0.831, 0.659, 0.290, 0.55)
  line:SetHeight(1)
  line:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
  line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) saveSpot(self) end)
  self:BuildGrip(f)
  f.segs, f.dividers = {}, {}
  for i, id in ipairs(M.ORDER) do
    local b = CreateFrame("Button", nil, f)
    b:SetHeight(M.H)
    b.text = UI.Text(b, "small", "text")
    b.text:SetPoint("CENTER")
    b.id = id
    if id == "xp" then self:BuildLevel(b) end
    b.hl = tex(b, "HIGHLIGHT", 1, 1, 1, 0.06)
    b.hl:SetAllPoints(b)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() if C.Call("IsShiftKeyDown") then f:StartMoving() end end)
    b:SetScript("OnDragStop", function() saveSpot(f) end)
    b:SetScript("OnEnter", function(self)
      local tt = rawget(_G, "GameTooltip")
      if not tt then return end
      tt:SetOwner(self, "ANCHOR_BOTTOM")
      ns.Safe("infobar:tip", M.Tip, M, self.id, tt)
      tt:Show()
    end)
    b:SetScript("OnLeave", function() local tt = rawget(_G, "GameTooltip") if tt then tt:Hide() end end)
    b:SetScript("OnClick", function(self) ns.Safe("infobar:click", M.Click, M, self.id) end)
    f.segs[i] = b
    local d = tex(f, "ARTWORK", 0.149, 0.169, 0.212, 1)
    d:SetSize(1, M.H - 8)
    f.dividers[i] = d
  end
  f.elapsed = 0
  f:SetScript("OnUpdate", function(self, dt)
    self.elapsed = self.elapsed + (dt or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    ns.Safe("infobar:update", M.Update, M)
  end)
  self.frame = f
  self:Place()
  return f
end

function M:Place()
  local f, p = self.frame, self:Settings().point
  if not f then return end
  f:ClearAllPoints()
  if type(p) == "table" and p[1] then f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -2) end
end

local function width(fs, fallback)
  local w = fs.GetStringWidth and fs:GetStringWidth()
  return type(w) == "number" and w > 0 and w or fallback
end

-- lay out the level part; returns its width
function M:LayoutLevel(b, extra)
  local st = self:LevelState()
  if not st then return nil end
  local pct, rested, xp, need, ready = st.pct, st.rested, st.xp, st.need, st.ready
  local level = st.level or 1
  b.lv:SetText("Lv " .. level)
  local x = 8 + width(b.lv, 34) + 6
  b.track:ClearAllPoints()
  b.track:SetPoint("LEFT", b, "LEFT", x, 0)
  local function seg(t, from, to)
    from, to = math.max(0, math.min(1, from)), math.max(0, math.min(1, to))
    if to - from <= 0.001 then t:Hide() return end
    t:ClearAllPoints()
    t:SetPoint("LEFT", b.track, "LEFT", M.BAR_W * from, 0)
    t:SetWidth(math.max(1, M.BAR_W * (to - from)))
    t:Show()
  end
  local done = xp / need
  seg(b.fill, 0, done)
  seg(b.rested, done, done + rested / 100)
  seg(b.ready, done, done + ready / need)
  b.pct:SetText(string.format("%.1f%%", pct))
  x = x + M.BAR_W + 8
  b.text:ClearAllPoints()
  b.text:SetText(extra or "")
  if extra and extra ~= "" then
    b.text:SetPoint("LEFT", b, "LEFT", x, 0)
    x = x + width(b.text, 60) + 8
  end
  local eta, _, secs = self:ETA()
  b.eta:SetText(eta or "")
  if secs then b.eta:SetTextColor(0.85, 0.87, 0.9) else b.eta:SetTextColor(0.56, 0.59, 0.65) end
  b.eta:ClearAllPoints()
  b.eta:SetPoint("LEFT", b, "LEFT", x, 0)
  return x + width(b.eta, 90) + 8
end

function M:Update()
  local f = self.frame
  if not f then return end
  self:TrackXP(now())
  local x, shown = 16, 0
  for i, b in ipairs(f.segs) do
    local ok, text = pcall(self.Text, self, b.id)
    local w
    if ok and text then
      if b.id == "xp" then
        local lok, lw = pcall(self.LayoutLevel, self, b, text)
        w = lok and lw or nil
      else
        b.text:SetText(text)
        w = width(b.text, 60) + 18
      end
    end
    local d = f.dividers[i]
    if w then
      if shown > 0 then
        d:ClearAllPoints()
        d:SetPoint("LEFT", f, "LEFT", x, 0)
        d:Show()
      else
        d:Hide()
      end
      b:SetWidth(w)
      b:ClearAllPoints()
      b:SetPoint("LEFT", f, "LEFT", x, 0)
      x = x + w
      shown = shown + 1
      b:Show()
    else
      d:Hide()
      b:Hide()
    end
  end
  f:SetWidth(x + 6)
end

function M:Apply()
  local s = self:Settings()
  if s.shown then
    self:Build():Show()
    self:Update()
  elseif self.frame then
    self.frame:Hide()
  end
end

function M:OnEnable()
  self:On("PLAYER_ENTERING_WORLD", function(mod) mod:TrackXP(now()) mod:Apply() end)
  self:On("PLAYER_XP_UPDATE", function(mod) mod:TrackXP(now()) end)
  self:On("PLAYER_LEVEL_UP", function(mod) mod:TrackXP(now()) end)
  for _, e in ipairs({ "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "QUEST_LOG_UPDATE" }) do
    self:On(e, function(mod) if mod.frame and mod.frame:IsShown() then mod:Update() end end)
  end
  if C.Call("IsLoggedIn") then self:Apply() end
end

function M:OnDisable() if self.frame then self.frame:Hide() end end

function M:Activity()
  return self:Settings().shown and "info bar shown" or "info bar hidden"
end

ns.AddCommand("bar", "the info bar: /ride bar on|off|reset (drag the grip on its left end to move it)", function(arg)
  arg = tostring(arg or ""):lower()
  local s = M:Settings()
  if arg == "on" or arg == "off" then s.shown = arg == "on"
  elseif arg == "reset" then s.point = nil M:Place()
  else s.shown = not s.shown end
  M:Apply()
  ns.Print("info bar %s", s.shown and "on" or "off")
end)
