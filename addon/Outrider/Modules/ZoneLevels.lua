-- Modules/ZoneLevels.lua  (requirement 2026-11-16: a world map overlay with
-- each area's level, so a level 15 player can pick an area to
-- level up in)
-- On a continent map every zone gets its level range over it ("Westfall
-- 10-20"), coloured for this character: green = your level, yellow = a few
-- levels up, red = too high, grey = too low for XP. On a zone map the
-- zone's own range shows at the top.
-- Where the numbers come from (never typed in by hand, hard rule 7):
--   seen      hostile creatures Outrider met in that zone (Discovery), when
--             there are at least SEEN of them: what Forever really has
--   classic   the creature pack (Classic data, QuestieDB), when not enough
--             were seen yet; Forever may differ, the tooltip says so
-- The range comes from the busiest WINDOW of creature levels (most of a
-- zone's creatures sit within a dozen levels), then its 10th to 90th
-- percentile: city guards at 55, a stray dragon or level 1 pets don't
-- stretch it (first test, 2026-11-16: Elwynn read 3-30). Rares and
-- bosses are left out; capital cities get no label.
-- On a zone map the zone is cut into a GRID x GRID grid and every part with
-- enough creatures gets its own small range where they spawn ("5-7"), so
-- the areas inside a zone show too (requested the same day). Labels are our own font strings on the map canvas,
-- drawn above Blizzard's pins (the art of an explored area is a pin and hid
-- the numbers; bug 2026-11-16: once an area was discovered, the numbers went
-- away); nothing of Blizzard's is changed. Data only.

local _, ns = ...
local C = ns.Compat
local M = ns:NewModule("ZoneLevels", {
  title = "Zone levels on the world map",
  phase = "P3",
  order = 55,
  defaults = { show = true },
})
ns.ZoneLevels = M

M.LEVEL = 1000        -- frame levels above the map canvas: over explored-area art and pins
M.SEEN = 8            -- creatures seen in a zone before their levels win over the pack
M.WINDOW = 12         -- levels: the busiest window of this width is the zone's
M.GRID = 4            -- zone map: areas per side
M.AREA_MIN = 3        -- creatures in an area before it gets a label
M.CITIES = { ["Stormwind City"] = true, Ironforge = true, Darnassus = true, Orgrimmar = true, ["Thunder Bluff"] = true,
  Undercity = true, Dalaran = true }
M.TYPE_CONTINENT, M.TYPE_ZONE = 2, 3

function M:OnInitialize() self.cache, self.labels, self.used = {}, {}, {} end

local function percentile(sorted, p)
  if #sorted == 0 then return nil end
  local i = math.max(1, math.min(#sorted, math.floor(p * (#sorted - 1) + 1.5)))
  return sorted[i]
end

-- lo, hi from a list of levels: the busiest window, then 10th-90th percentile (pure).
function M.Trim(levels, window)
  local t = {}
  for _, v in ipairs(levels) do if type(v) == "number" and v > 1 then t[#t + 1] = v end end
  if #t == 0 then return nil end
  table.sort(t)
  window = window or M.WINDOW
  local bestI, bestJ, j = 1, 1, 1
  for i = 1, #t do
    if j < i then j = i end
    while j < #t and t[j + 1] - t[i] <= window do j = j + 1 end
    if j - i > bestJ - bestI then bestI, bestJ = i, j end
  end
  local w = {}
  for k = bestI, bestJ do w[#w + 1] = t[k] end
  return percentile(w, 0.1), percentile(w, 0.9)
end

local function isMob(e)
  local cls = e.classification
  return tonumber(e.level) and e.creatureType and e.creatureType ~= "Critter" and not e.title
    and not (e.roles and next(e.roles)) and cls ~= "rare" and cls ~= "rareelite" and cls ~= "worldboss"
end

-- Level range for one zone: lo, hi, source ("seen" | "guide" | "classic"), count.
-- "guide": the leveling knowledge base (Data/Leveling.lua, Wowhead's Forever
-- guides) beats Classic data, so new zones like Riverglades get a range.
function M:Range(mapID)
  local c = self.cache[mapID]
  if c then return c.lo, c.hi, c.source, c.n end
  local seen = {}
  local d = ns.db.global.discovered
  for _, e in pairs(type(d) == "table" and type(d.npcs) == "table" and d.npcs or {}) do
    if e.mapID == mapID and isMob(e) then seen[#seen + 1] = tonumber(e.level) end
  end
  local lo, hi, source, n
  if #seen >= M.SEEN then
    lo, hi = M.Trim(seen)
    source, n = "seen", #seen
  end
  local guide = not lo and ns.Travel and ns.Data:Get("zoneguide", tostring(ns.Travel.ZoneName(mapID) or ""))
  if guide and guide.lo and guide.hi then
    lo, hi, source, n = guide.lo, guide.hi, "guide", 0
  elseif not lo then
    local mobs = ns.Finder and ns.Finder:Mobs()
    local rows = mobs and mobs[mapID]
    local levels = {}
    for _, r in ipairs(rows or {}) do
      local rlo, rhi, rank = r[3], r[4], r[5]
      if type(rlo) == "number" and type(rhi) == "number" and rank ~= 2 and rank ~= 3 and rank ~= 4 then
        levels[#levels + 1] = rlo
        levels[#levels + 1] = rhi
      end
    end
    if #levels >= 6 then
      lo, hi = M.Trim(levels)
      source, n = "classic", #levels / 2
    end
  end
  if lo and hi and lo > hi then lo, hi = hi, lo end
  self.cache[mapID] = { lo = lo, hi = hi, source = source, n = n }
  return lo, hi, source, n
end

-- Areas inside one zone: { x, y, lo, hi, source } where creatures spawn.
function M:Areas(mapID)
  local key = "areas-" .. mapID
  if self.cache[key] then return self.cache[key].list end
  local G = M.GRID
  local cells = {}
  local function cell(x, y)
    if type(x) ~= "number" or type(y) ~= "number" or x <= 0 or y <= 0 or x >= 1 or y >= 1 then return nil end
    local k = math.floor(x * G) * G + math.floor(y * G)
    local c = cells[k]
    if not c then c = { seen = {}, pack = {}, sx = 0, sy = 0, n = 0 } cells[k] = c end
    c.sx, c.sy, c.n = c.sx + x, c.sy + y, c.n + 1
    return c
  end
  local d = ns.db.global.discovered
  for _, e in pairs(type(d) == "table" and type(d.npcs) == "table" and d.npcs or {}) do
    if e.mapID == mapID and isMob(e) then
      local c = cell(e.x, e.y)
      if c then c.seen[#c.seen + 1] = tonumber(e.level) end
    end
  end
  local mobs = ns.Finder and ns.Finder:Mobs()
  for _, r in ipairs(mobs and mobs[mapID] or {}) do
    local rlo, rhi, rank, pts = r[3], r[4], r[5], r[6]
    if type(rlo) == "number" and type(rhi) == "number" and rank ~= 2 and rank ~= 3 and rank ~= 4 and type(pts) == "table" then
      local done = {}
      for i = 1, #pts - 1, 2 do
        local c = cell(pts[i], pts[i + 1])
        if c and not done[c] then
          done[c] = true
          c.pack[#c.pack + 1] = rlo
          c.pack[#c.pack + 1] = rhi
        end
      end
    end
  end
  local list = {}
  for _, c in pairs(cells) do
    local levels, source = c.seen, "seen"
    if #levels < M.AREA_MIN then levels, source = c.pack, "classic" end
    local enough = (source == "seen" and #levels >= M.AREA_MIN) or #levels >= M.AREA_MIN * 2
    if enough then
      local lo, hi = M.Trim(levels, 8)
      if lo then list[#list + 1] = { x = c.sx / c.n, y = c.sy / c.n, lo = lo, hi = hi, source = source } end
    end
  end
  table.sort(list, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.x < b.x end)
  self.cache[key] = { list = list }
  return list
end

-- Colour name for a range at this level (pure).
function M.Color(lo, hi, level)
  if hi < level - 5 then return "muted" end      -- grey: little XP left there
  if lo > level + 4 then return "bad" end        -- red: too high
  if lo > level + 1 then return "warn" end       -- yellow: a stretch
  return "good"                                   -- green: your level
end

M.WORDS = { muted = "too low for good XP", bad = "too high for you", warn = "a few levels above you", good = "right for your level" }

-- Labels for the map on show: { mapID, name, lo, hi, source, x, y, color } (pure but for the client calls).
function M:Labels(mapID)
  local info = C.Call("C_Map.GetMapInfo", mapID)
  if type(info) ~= "table" then return {} end
  local level = C.Call("UnitLevel", "player") or 1
  local out = {}
  local function add(id, name, x, y, rect)
    local lo, hi, source = self:Range(id)
    if lo then
      out[#out + 1] = { mapID = id, name = name, lo = lo, hi = hi, source = source, x = x, y = y, color = M.Color(lo, hi, level),
        rect = rect, size = rect and (rect[2] - rect[1]) * (rect[4] - rect[3]) or nil }
    end
  end
  local function asZone()
    add(mapID, info.name, 0.5, 0.06)
    for _, a in ipairs(self:Areas(mapID)) do
      out[#out + 1] = { mapID = mapID, area = true, name = info.name, lo = a.lo, hi = a.hi, source = a.source, x = a.x, y = a.y,
        color = M.Color(a.lo, a.hi, level) }
    end
  end
  if M.CITIES[info.name or ""] then
    return out -- a capital: its guards are level 55, not the zone's level
  elseif info.mapType == M.TYPE_ZONE then
    asZone()
  elseif info.mapType == M.TYPE_CONTINENT then
    for _, kid in ipairs(C.Call("C_Map.GetMapChildrenInfo", mapID) or {}) do
      local k = C.Call("C_Map.GetMapInfo", kid.mapID)
      if type(k) == "table" and k.mapType == M.TYPE_ZONE and (k.parentMapID == mapID or k.parentMapID == nil)
        and not M.CITIES[k.name or kid.name or ""] then
        local x1, x2, y1, y2 = C.Call("C_Map.GetMapRectOnMap", kid.mapID, mapID)
        if type(x1) == "number" and type(y1) == "number" and x2 and y2 and x2 > x1 then
          add(kid.mapID, k.name or kid.name, (x1 + x2) / 2, (y1 + y2) / 2, { x1, x2, y1, y2 })
        end
      end
    end
    -- a world of one zone (Zephras Isle is its own continent: bug
    -- 2026-11-21, no levels on its map): label it like a zone
    if #out == 0 then asZone() end
  end
  return out
end

function M:Text(l)
  local range = l.lo == l.hi and tostring(l.lo) or string.format("%d-%d", l.lo, l.hi)
  if l.area then return range end
  return string.format("%s\n%s", tostring(l.name), range)
end

-- Where each label goes so none covers another (pure). Bug 2026-12-01: on
-- Eastern Kingdoms the names sat on top of each other (Searing Gorge, Badlands,
-- Burning Steppes, Redridge, Riverglades). items = { x, y, w, h, cw, ch, rect,
-- size } in the labels' own units, y down; rect = { x1, x2, y1, y2 } the zone.
-- Bigger zones are placed first. A label that would overlap tries nearby spots
-- inside its zone; then its compact form (cw x ch, one smaller line); failing
-- that, the compact spot that overlaps least. A label is never hidden.
-- Returns { x, y, compact } per item.
M.NUDGE = { { 0, 0 }, { 0, -0.6 }, { 0, 0.6 }, { -0.4, 0 }, { 0.4, 0 }, { 0, -1.1 }, { 0, 1.1 },
  { -0.4, -0.6 }, { 0.4, -0.6 }, { -0.4, 0.6 }, { 0.4, 0.6 }, { 0, -1.6 }, { 0, 1.6 } }
M.PAD = 2
function M.Layout(items)
  local order = {}
  for i = 1, #items do order[i] = i end
  table.sort(order, function(a, b)
    local sa, sb = items[a].size or 0, items[b].size or 0
    if sa ~= sb then return sa > sb end
    return a < b
  end)
  local placed, out = {}, {}
  local function overlap(x, y, w, h)
    local total = 0
    for _, p in ipairs(placed) do
      local ox = math.min(x + w / 2, p.x + p.w / 2) - math.max(x - w / 2, p.x - p.w / 2) + M.PAD
      local oy = math.min(y + h / 2, p.y + p.h / 2) - math.max(y - h / 2, p.y - p.h / 2) + M.PAD
      if ox > 0 and oy > 0 then total = total + ox * oy end
    end
    return total
  end
  local function inside(it, x, y)
    local r = it.rect
    return not r or (x >= r[1] and x <= r[2] and y >= r[3] and y <= r[4])
  end
  local function try(it, w, h)
    for _, d in ipairs(M.NUDGE) do
      local x, y = it.x + d[1] * w, it.y + d[2] * h
      if inside(it, x, y) and overlap(x, y, w, h) == 0 then return x, y end
    end
  end
  for _, i in ipairs(order) do
    local it = items[i]
    local w, h, compact = it.w, it.h, false
    local x, y = try(it, w, h)
    if not x and it.cw then
      w, h, compact = it.cw, it.ch, true
      x, y = try(it, w, h)
    end
    if not x then
      local best
      for _, d in ipairs(M.NUDGE) do
        local cx, cy = it.x + d[1] * w, it.y + d[2] * h
        if inside(it, cx, cy) then
          local o = overlap(cx, cy, w, h)
          if not best or o < best then best, x, y = o, cx, cy end
        end
      end
      x, y = x or it.x, y or it.y
    end
    placed[#placed + 1] = { x = x, y = y, w = w, h = h }
    out[i] = { x = x, y = y, compact = compact }
  end
  return out
end

-- width of a font string's text, or an estimate where the client can't say
local function textWidth(fs, text, px)
  local w = fs.GetStringWidth and fs:GetStringWidth()
  if type(w) == "number" and w > 0 then return w end
  return #tostring(text or "") * (px or 9) * 0.6
end

local function label(self, canvas, i)
  local f = self.labels[i]
  if not f then
    f = CreateFrame("Frame", nil, canvas)
    f:SetSize(240, 34)   -- wide: long names ("Western Plaguelands") are never cut to "..."
    -- two lines of their own (2026-11-23: one string holding the name, a line
    -- break and the range, with word wrap off, drew only the name)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetPoint("TOP", f, "TOP", 0, 0)
    f.text:SetWidth(240)
    if f.text.SetWordWrap then f.text:SetWordWrap(false) end
    if f.text.SetShadowOffset then f.text:SetShadowOffset(1, -1) end
    f.range = f:CreateFontString(nil, "OVERLAY")
    f.range:SetPoint("TOP", f.text, "BOTTOM", 0, -1)
    if f.range.SetWordWrap then f.range:SetWordWrap(false) end
    if f.range.SetShadowOffset then f.range:SetShadowOffset(1, -1) end
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(fr)
      local l = fr.data
      if not l then return end
      GameTooltip:SetOwner(fr, "ANCHOR_RIGHT")
      GameTooltip:AddLine(string.format("%s%s: levels %d-%d", tostring(l.name), l.area and " (this area)" or "", l.lo, l.hi))
      GameTooltip:AddLine(M.WORDS[l.color] or "", ns.Theme:Color(l.color))
      GameTooltip:AddLine(l.source == "seen" and "From the creatures you met there."
        or l.source == "guide" and "From the WoW Forever leveling guides: checked once you meet the creatures there."
        or "From Classic creature data: Forever may differ until you've been there.", ns.Theme:Color("muted"))
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.labels[i] = f
  end
  f:SetParent(canvas)
  f:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + M.LEVEL)
  return f
end

function M:Hide()
  for _, f in ipairs(self.used) do f:Hide() end
  self.used = {}
end

function M:Refresh()
  self:Hide()
  local map = rawget(_G, "WorldMapFrame")
  if not (map and map.GetCanvas and map.GetMapID and self:Settings().show) then return end
  local mapID = map:GetMapID()
  if not mapID then return end
  local canvas = map:GetCanvas()
  local w, h = canvas:GetWidth(), canvas:GetHeight()
  local scale = canvas.GetScale and canvas:GetScale() or 1
  if scale <= 0 then scale = 1 end
  -- above everything on the map: on Forever the explored-area art sits higher
  -- than canvas + 1000, and every area range on explored land was hidden under
  -- it (2026-11-23, Teldrassil: 8 labels drawn, none seen)
  local top = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + M.LEVEL
  local mine = {}
  for _, f in ipairs(self.labels) do mine[f] = true end
  if canvas.GetChildren then
    for _, child in ipairs({ canvas:GetChildren() }) do
      if not mine[child] and child.GetFrameLevel then
        local lv = child:GetFrameLevel()
        if type(lv) == "number" and lv >= top and lv < 60000 then top = lv + 1 end
      end
    end
  end
  self.top = top
  local labels, items, frames = self:Labels(mapID), {}, {}
  local function font(fs, obj) if fs.SetFontObject then fs:SetFontObject(obj) end end
  for i, l in ipairs(labels) do
    local f = label(self, canvas, i)
    frames[i] = f
    f:SetFrameLevel(top)
    f.data = l
    local range = l.lo == l.hi and tostring(l.lo) or string.format("%d-%d", l.lo, l.hi)
    l.rangeText = range
    -- compact form, measured first: name and range on one smaller line
    local cw, ch
    if not l.area then
      font(f.text, "GameFontNormal")
      local one = tostring(l.name) .. " " .. range
      f.text:SetText(one)
      cw, ch = textWidth(f.text, one, 13) + 6, 16
    end
    -- full form: a size up (owner request 2026-11-16: slightly bigger, easier to see)
    font(f.text, l.area and "GameFontNormal" or "GameFontNormalLarge")
    font(f.range, "GameFontNormalLarge")
    f.text:SetText(l.area and range or tostring(l.name))
    f.range:SetText(l.area and "" or range)
    local fw = math.max(textWidth(f.text, l.area and range or l.name, l.area and 13 or 17), l.area and 0 or textWidth(f.range, range, 17))
    local r = l.rect
    items[i] = { x = l.x * w * scale, y = l.y * h * scale, w = fw + 6, h = l.area and 18 or 38, cw = cw, ch = ch, size = l.size,
      rect = r and { r[1] * w * scale, r[2] * w * scale, r[3] * h * scale, r[4] * h * scale } or nil }
  end
  local spots = M.Layout(items)
  for i, l in ipairs(labels) do
    local f, s = frames[i], spots[i]
    l.compact = s.compact
    if s.compact then
      font(f.text, "GameFontNormal")
      f.text:SetText(tostring(l.name) .. " " .. l.rangeText)
      f.range:SetText("")
    end
    f.range:SetShown(not l.area and not s.compact)
    f:SetSize(s.compact and items[i].cw or items[i].w, s.compact and items[i].ch or items[i].h)
    f.text:SetWidth(s.compact and items[i].cw or items[i].w)
    f.text:SetTextColor(ns.Theme:Color(l.color))
    f.range:SetTextColor(ns.Theme:Color(l.color))
    f:SetScale(1 / scale)
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvas, "TOPLEFT", s.x, -s.y)
    f:Show()
    self.used[#self.used + 1] = f
  end
  -- one line per map per session, also when nothing could be drawn (a blank
  -- map is then visible in the log, not only on Gary's screen)
  self.loggedMaps = self.loggedMaps or {}
  if not self.loggedMaps[mapID] then
    self.loggedMaps[mapID] = true
    local info = C.Call("C_Map.GetMapInfo", mapID)
    local where = {}
    for i, f in ipairs(self.used) do
      if i > 8 then break end
      local l = f.data
      where[#where + 1] = string.format("%s %.2f,%.2f%s%s", (self:Text(l):gsub("\n", " ")), l.x, l.y,
        l.compact and " compact" or "", f:IsShown() and "" or " hidden")
    end
    local nCompact = 0
    for _, f in ipairs(self.used) do if f.data and f.data.compact then nCompact = nCompact + 1 end end
    local mobs = ns.Finder and ns.Finder:Mobs()
    self:Info("zone levels on map %d (type %s): %d labels (%d on one line to fit) at frame level %d, canvas %.0fx%.0f scale %.2f, creature pack %s (%d rows here): %s",
      mapID, tostring(type(info) == "table" and info.mapType), #self.used, nCompact, self.top or 0, w or 0, h or 0, scale or 0,
      mobs and "loaded" or "missing", mobs and mobs[mapID] and #mobs[mapID] or 0, table.concat(where, "; "))
  end
end

function M:OnEnable()
  local map = rawget(_G, "WorldMapFrame")
  if not (map and map.HookScript) then return end
  if not M.hooked then
    M.hooked = true
    map:HookScript("OnShow", function() if M.enabled then ns.Safe("zonelevels", M.Refresh, M) end end)
    if type(map.OnMapChanged) == "function" then
      hooksecurefunc(map, "OnMapChanged", function() if M.enabled then ns.Safe("zonelevels", M.Refresh, M) end end)
    end
  end
  -- new creatures seen or a level up change the numbers and colours
  self:On("PLAYER_LEVEL_UP", function(mod) mod.cache = {} end)
  self:On("ZONE_CHANGED_NEW_AREA", function(mod) mod.cache = {} end)
end

function M:OnDisable() self:Hide() end

function M:Activity()
  return "level ranges over each zone on the world map (green = your level)"
end

ns.AddCommand("zonelevels", "[on|off]  level ranges over zones on the world map", function(arg)
  arg = (arg or ""):lower()
  local s = M:Settings()
  if arg == "on" or arg == "off" then s.show = arg == "on" end
  ns.Print("zone levels on the world map: %s", s.show and "on" or "off")
  M:Refresh()
end)
