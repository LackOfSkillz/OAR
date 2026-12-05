-- Modules/Sim.lua
-- The practice sim page (Gary, 2026-12-04, from a web sim's screenshot: "it
-- should also have a damage/heal/tank sim like this"). Character, Your class,
-- Practice sim: your own spells on a 12-key bar against training dummies
-- (Damage), dummies that hit back (Tank) or a party taking damage (Healing).
-- Press the bar's buttons or 1-= while the page is open; Tab changes target,
-- R resets, Enter starts. Results: damage or healing per second and each
-- spell's share. Numbers come from your spells' tooltips and your stats;
-- the engine is Modules/SimCore.lua.
-- Rule 1: nothing is cast in the game. The page reads keys only while it is
-- shown and you are out of combat, and only the keys it uses are kept from
-- the game (everything else, Escape and WASD included, goes through).

local _, ns = ...
local C = ns.Compat
local S = ns.SimCore
local M = ns:NewModule("Sim", {
  title = "Practice sim",
  phase = "P6",
  order = 88,
  defaults = { mode = "damage", dummies = 1, infinite = false, length = 60 },
})
ns.Sim = M

M.SLOTS = 12
M.KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
M.KINDS = { "ranged", "melee", "heal" }
M.CASTERS = { MAGE = true, PRIEST = true, WARLOCK = true }

local function num(v) return tonumber(C.Readable(v)) end
local function fmt(n)
  n = math.floor((n or 0) + 0.5)
  if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
  return tostring(n)
end

-- ------------------------------------------------------------ your numbers
-- What a spell does in the sim, from its tooltip (TalentSim.Spell) plus its
-- cost and whether it hits several enemies; nil for spells with no number.
function M.SimSpell(name, weaponAvg)
  local TS = ns.TalentSim
  local s = TS and TS.Spell(name)
  if not (s and s.avg and s.avg > 0) then return nil end
  local text = C.Readable(C.Call("C_Spell.GetSpellDescription", s.id))
  local low = type(text) == "string" and text:lower() or ""
  if not s.heal and not low:find("damage", 1, true) then return nil end -- "for 30 min" is not damage
  local costs = C.Call("C_Spell.GetSpellPowerCost", s.id)
  if type(costs) ~= "table" then costs = C.Call("GetSpellPowerCost", s.id) end
  local cost = 0
  if type(costs) == "table" and type(costs[1]) == "table" then cost = num(costs[1].cost) or 0 end
  s.cost = cost
  s.aoe = S.IsAoe(low)
  s.melee = low:find("weapon damage", 1, true) ~= nil
  if s.melee and weaponAvg and low:find("increases weapon damage", 1, true) then s.avg = s.avg + weaponAvg end
  s.icon = C.SpellIcon(s.id)
  return s
end

-- Your stats for the sim (the client's own numbers; unknown ones are 0).
function M.Player()
  local cls = ns.PlayerClass()
  local p = { class = cls, name = C.Readable(C.Call("UnitName", "player")) or "You" }
  p.hp = num(C.Call("UnitHealthMax", "player")) or 1000
  p.level = num(C.Call("UnitLevel", "player")) or 1
  local ptype = num(C.Call("UnitPowerType", "player"))
  p.powerType = ptype == 1 and "rage" or ptype == 3 and "energy" or "mana"
  p.maxPower = num(C.Call("UnitPowerMax", "player", ptype or 0)) or 1000
  local caster = M.CASTERS[cls] or p.powerType == "mana" and cls ~= "HUNTER" and cls ~= "PALADIN"
  local crit = caster and num(C.Call("GetSpellCritChance", 2)) or num(C.Call("GetCritChance"))
  if cls == "HUNTER" then crit = num(C.Call("GetRangedCritChance")) or crit end
  p.crit = math.max(0, math.min(100, crit or 0)) / 100
  local _, armor = C.Call("UnitArmor", "player")
  p.armor = num(armor) or num((C.Call("UnitArmor", "player"))) or 0
  p.dodge = num(C.Call("GetDodgeChance")) or 0
  p.parry = num(C.Call("GetParryChance")) or 0
  local base, casting = C.Call("GetManaRegen")
  p.regen = num(casting) or num(base) or 0
  -- auto attack: a hunter's ranged weapon, a fighter's melee weapon
  if cls == "HUNTER" then
    local speed, lo, hi = C.Call("UnitRangedDamage", "player")
    speed, lo, hi = num(speed), num(lo), num(hi)
    if speed and speed > 0 and lo and hi then p.auto = { min = lo, max = hi, speed = speed } end
  elseif not caster then
    local lo, hi = C.Call("UnitDamage", "player")
    local speed = num((C.Call("UnitAttackSpeed", "player")))
    lo, hi = num(lo), num(hi)
    if speed and speed > 0 and lo and hi then p.auto = { min = lo, max = hi, speed = speed, melee = true } end
  end
  return p
end

-- The bar: your Fight and Heal keys' spells first, then any other spell you
-- know with a number in its tooltip, up to 12.
function M.Bar(player)
  local weaponAvg = player and player.auto and (player.auto.min + player.auto.max) / 2 or nil
  local out, seen = {}, {}
  local function add(name)
    if #out >= M.SLOTS or not name or seen[name:lower()] then return end
    seen[name:lower()] = true
    local s = M.SimSpell(name, weaponAvg)
    if s then out[#out + 1] = s end
  end
  local TS = ns.TalentSim
  for _, kind in ipairs(M.KINDS) do
    for _, name in ipairs(TS and TS.KeySpells(kind) or {}) do add(name) end
  end
  local SB = ns.Spellbook
  local rest = {}
  for _, e in pairs(SB and SB.spells or {}) do rest[#rest + 1] = e.name end
  table.sort(rest)
  for _, name in ipairs(rest) do add(name) end
  return out
end

-- A new fight with the page's settings.
function M:NewFight()
  local s = self:Settings()
  self.player = self.player or M.Player()
  self.bar = self.bar or M.Bar(self.player)
  self.fight = S.New({ mode = s.mode, dummies = s.dummies, infinite = s.infinite, length = s.length,
    seed = math.floor((GetTime and GetTime() or 0) * 1000), spells = self.bar, player = self.player })
  self.lastMsg = nil
  return self.fight
end

-- Read your spells and stats again (after a level, a talent or new gear).
function M:Reload()
  self.player, self.bar = M.Player(), nil
  self.bar = M.Bar(self.player)
  self:NewFight()
end

function M:Press(slot)
  local st = self.fight or self:NewFight()
  local ok, why = S.Press(st, slot)
  if not ok then
    local words = { gcd = "not ready", cooldown = "on cooldown", power = "not enough " .. st.player.powerType,
      casting = "already casting", target = st.mode == "heal" and "heals only here" or "no target", stopped = "press R for a new fight" }
    self.lastMsg = words[why]
  else
    self.lastMsg = nil
  end
  self:Paint()
  return ok
end

function M:Reset()
  self:NewFight()
  self:Paint()
end

function M:Start()
  local st = self.fight or self:NewFight()
  if st.done then st = self:NewFight() end
  S.Start(st)
  self:Paint()
end

function M:QuickRun()
  local st = self:NewFight()
  local order = {}
  for i = 1, #st.spells do order[i] = i end
  S.AutoRun(st, order)
  self:Paint()
end

-- Words for a finished (or running) fight.
function M.Report(r)
  local lines = {}
  local secs = math.floor(r.seconds + 0.5)
  if r.mode == "heal" then
    lines[1] = string.format("%.0f healing per second over %d s: %s healed, %s overheal, %d death%s.",
      r.hps, secs, fmt(r.healed), fmt(r.overheal), r.deaths, r.deaths == 1 and "" or "s")
  elseif r.mode == "tank" then
    lines[1] = string.format("%s %d s: %.0f damage taken per second (%d hits avoided), %.0f damage per second dealt.",
      r.alive and "Still standing after" or "Died after", secs, r.dtps, r.avoided, r.dps)
  else
    lines[1] = string.format("%.0f damage per second over %d s (%s damage).", r.dps, secs, fmt(r.damage))
  end
  for i, row in ipairs(r.rows) do
    if i > 8 then break end
    lines[#lines + 1] = string.format("  %s  %d%%  %s in %d cast%s%s", row.name, math.floor(row.share * 100 + 0.5),
      fmt(row.amount), row.casts, row.casts == 1 and "" or "s",
      row.hits > 0 and row.crits > 0 and string.format(", %d%% crits", math.floor(row.crits / row.hits * 100 + 0.5)) or "")
  end
  return table.concat(lines, "\n")
end

-- ------------------------------------------------------------ page
local function Bar(parent, w, h, r, g, b)
  local bar = CreateFrame("StatusBar", nil, parent)
  bar:SetSize(w, h)
  bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  bar:SetStatusBarColor(r, g, b)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(1)
  bar.bg = bar:CreateTexture(nil, "BACKGROUND")
  bar.bg:SetAllPoints()
  bar.bg:SetColorTexture(0, 0, 0, 0.6)
  bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.text:SetPoint("CENTER")
  function bar:Set(v, max, label)
    max = math.max(1, max or 1)
    self:SetMinMaxValues(0, max)
    self:SetValue(math.max(0, math.min(max, v or 0)))
    self.text:SetText(label or string.format("%s / %s", math.floor(v or 0), math.floor(max)))
  end
  return bar
end


function M:BuildPage(p)
  local UI, Theme = ns.UI, ns.Theme
  self.page = p
  local s = self:Settings()

  local title = UI.Display(p, "page")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText("Practice sim")
  local purpose = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  purpose:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  purpose:SetPoint("RIGHT", p, "RIGHT", -12, 0)
  purpose:SetJustifyH("LEFT")
  purpose:SetText("Try your keys on training dummies without leaving town. 1. Pick a test. 2. Press Start (Enter). 3. Press 1 to = for your spells and read how you did.")

  -- the test and its options
  local tabs = UI:Tabs(p, { { "damage", "Damage" }, { "tank", "Tank" }, { "heal", "Healing" } }, function(id)
    s.mode = id
    M:Reset()
  end)
  tabs:SetPoint("TOPLEFT", purpose, "BOTTOMLEFT", 0, -10)
  tabs:SetWidth(260)
  self.tabs = tabs
  local one = UI:Chip(p, "1 dummy", function() s.dummies = 1 M:Reset() end)
  one:SetPoint("LEFT", tabs, "LEFT", 280, 0)
  local five = UI:Chip(p, "5 dummies", function() s.dummies = 5 M:Reset() end)
  five:SetPoint("LEFT", one, "RIGHT", 6, 0)
  self.chips = { one, five }
  local length = UI:Dropdown(p, 110, { { 30, "30 seconds" }, { 60, "1 minute" }, { 120, "2 minutes" } },
    function() return s.length end, function(v) s.length = v M:Reset() end)
  length:SetPoint("LEFT", five, "RIGHT", 12, 0)
  local inf = UI:Check(p, "Infinite mana", function() return s.infinite end, function(v) s.infinite = v and true or false M:Reset() end)
  inf:SetWidth(150)
  inf:SetPoint("LEFT", length, "RIGHT", 12, 0)
  local reload = UI:Button(p, "Read my spells again", 150, function() M:Reload() M:BuildActionBar() M:Paint() end)
  reload:SetPoint("LEFT", inf, "RIGHT", 8, 0)

  -- the arena
  local arena = UI:Card(p)
  arena:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -12)
  arena:SetPoint("RIGHT", p, "RIGHT", -12, 0)
  arena:SetHeight(250)
  self.arena = arena
  local hint = arena:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 10, -8)
  self.hint = hint
  local clock = UI.Display(arena, "card")
  clock:SetPoint("TOP", 0, -10)
  self.clock = clock

  local me = UI:Portrait(arena, 56)
  me:SetPoint("LEFT", 40, 10)
  me:SetUnit("player")
  local myName = arena:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  myName:SetPoint("BOTTOMLEFT", me, "TOPLEFT", 0, 6)
  myName:SetText(C.Readable(C.Call("UnitName", "player")) or "You")
  self.hp = Bar(arena, 200, 16, 0.2, 0.75, 0.25)
  self.hp:SetPoint("TOPLEFT", me, "BOTTOMLEFT", 0, -10)
  self.power = Bar(arena, 200, 12, 0.25, 0.45, 1)
  self.power:SetPoint("TOPLEFT", self.hp, "BOTTOMLEFT", 0, -3)
  self.cast = Bar(arena, 200, 12, 0.95, 0.75, 0.25)
  self.cast:SetPoint("TOPLEFT", self.power, "BOTTOMLEFT", 0, -6)

  -- dummies or the party: five rows on the right, click one to target it
  self.rows = {}
  for i = 1, 5 do
    local row = CreateFrame("Button", nil, arena, Theme:BackdropTemplate())
    row:SetSize(280, 30)
    row:SetPoint("TOPRIGHT", -24, -30 - (i - 1) * 40)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.bar = Bar(row, 240, 13, 0.75, 0.2, 0.2)
    row.bar:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row:SetScript("OnClick", function() if M.fight then S.SetTarget(M.fight, i) M:Paint() end end)
    self.rows[i] = row
  end

  -- Start overlay
  local start = UI:PrimaryButton(arena, "Start (Enter)", 150, function() M:Start() end)
  start:SetPoint("CENTER", -20, 0)
  self.startBtn = start
  local what = arena:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  what:SetPoint("TOP", start, "BOTTOM", 0, -6)
  self.what = what
  local msg = arena:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  msg:SetPoint("BOTTOM", 0, 12)
  self.msg = msg

  -- the bar
  local holder = CreateFrame("Frame", nil, p)
  holder:SetPoint("TOPLEFT", arena, "BOTTOMLEFT", 0, -10)
  holder:SetSize(M.SLOTS * 46, 44)
  self.holder = holder
  self:BuildActionBar()
  local keys = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  keys:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -4)
  keys:SetText("1 to = your spells  ·  Tab next target  ·  R new fight  ·  Enter start  ·  click a dummy or party member to target it")
  local quick = UI:Button(p, "Quick run", 100, function() M:QuickRun() end)
  quick:SetPoint("LEFT", holder, "RIGHT", 12, 0)
  UI.Tip(quick, "Quick run", "Plays the whole fight at once, pressing the first ready button from left to right: a quick look at what your bar order does.")

  -- results
  local res = UI:Card(p, true)
  res:SetPoint("TOPLEFT", keys, "BOTTOMLEFT", 0, -10)
  res:SetPoint("RIGHT", p, "RIGHT", -12, 0)
  res:SetHeight(170)
  self.result = res:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  self.result:SetPoint("TOPLEFT", 14, -10)
  self.result:SetPoint("RIGHT", res, "RIGHT", -10, 0)
  self.result:SetJustifyH("LEFT")
  self.result:SetJustifyV("TOP")
  local foot = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("TOPLEFT", res, "BOTTOMLEFT", 0, -6)
  foot:SetPoint("RIGHT", p, "RIGHT", -12, 0)
  foot:SetJustifyH("LEFT")
  foot:SetText("Simulated from your spells' tooltips and your character's stats: talents that change spells, procs, threat and resistances aren't counted, and the dummy and party damage are Outrider's test settings, not game data. Nothing here is cast in the game.")

  -- the clock and the keys
  arena:EnableKeyboard(false)
  local acc = 0
  arena:SetScript("OnUpdate", function(_, elapsed)
    local st = M.fight
    if not (st and st.running) then return end
    S.Tick(st, elapsed or 0)
    acc = acc + (elapsed or 0)
    if acc >= 0.05 or st.done then acc = 0 ns.Safe("sim:paint", M.Paint, M) end
  end)
  arena:SetScript("OnKeyDown", function(fr, key) ns.Safe("sim:key", M.Key, M, fr, key) end)
  p:HookScript("OnShow", function() M:Keyboard(true) end)
  p:HookScript("OnHide", function() M:Keyboard(false) if M.fight then M.fight.running = false end end)
  self:NewFight()
  self:Paint()
  self:Keyboard(true)
end

function M:BuildActionBar()
  local holder = self.holder
  if not holder then return end
  self.buttons = self.buttons or {}
  for i = 1, M.SLOTS do
    local b = self.buttons[i]
    if not b then
      b = CreateFrame("Button", nil, holder, ns.Theme:BackdropTemplate())
      b:SetSize(42, 42)
      b:SetPoint("LEFT", (i - 1) * 46, 0)
      ns.Theme:ApplyPanel(b, "raised", "strong")
      b.icon = b:CreateTexture(nil, "ARTWORK")
      b.icon:SetPoint("TOPLEFT", 2, -2)
      b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
      b.shade = b:CreateTexture(nil, "OVERLAY")
      b.shade:SetAllPoints(b.icon)
      b.shade:SetColorTexture(0, 0, 0, 0.6)
      b.cd = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
      b.cd:SetPoint("CENTER")
      b.key = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      b.key:SetPoint("TOPRIGHT", -3, -3)
      b.key:SetText(M.KEYS[i])
      b:SetScript("OnClick", function() M:Press(i) end)
      b:SetScript("OnEnter", function(fr)
        local sp = M.bar and M.bar[i]
        if not sp then return end
        GameTooltip:SetOwner(fr, "ANCHOR_TOP")
        GameTooltip:AddLine(sp.name)
        local kind = sp.heal and "heals" or "damage"
        GameTooltip:AddLine(string.format("%s %s%s", fmt(sp.avg), kind, sp.dot and string.format(" over %s s", sp.dot) or ""), 1, 1, 1)
        GameTooltip:AddLine(string.format("cast %s s, cooldown %s s, costs %s%s", sp.cast or 0, sp.cd or 0, fmt(sp.cost), sp.aoe and ", hits every dummy" or ""), 0.7, 0.7, 0.7)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      self.buttons[i] = b
    end
    local sp = self.bar and self.bar[i]
    if sp then
      b.icon:SetTexture(sp.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      b.icon:Show()
    else
      b.icon:Hide()
    end
  end
end

-- Keys only while the page is shown and you are out of combat.
function M:Keyboard(on)
  local a = self.arena
  if not a then return end
  local combat = C.Call("InCombatLockdown")
  a:EnableKeyboard(on and not combat and true or false)
end

local KEYSLOT = {}
for i, k in ipairs(M.KEYS) do KEYSLOT[k] = i end

function M:Key(frame, key)
  if C.Call("InCombatLockdown") then frame:EnableKeyboard(false) return end
  local slot = KEYSLOT[key]
  local used = true
  if slot then self:Press(slot)
  elseif key == "TAB" then if self.fight then S.NextTarget(self.fight) self:Paint() end
  elseif key == "R" then self:Reset()
  elseif key == "ENTER" then self:Start()
  else used = false end
  if frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(not used) end
end

local WHAT = { damage = "Damage test", tank = "Tank test", heal = "Healing test" }
local HINT = { damage = "Dummies that never hit back. You are hit capped.", tank = "The dummies hit you: armor, dodge and parry count.",
  heal = "Your party takes damage: click a member (or Tab), then heal." }

function M:Paint()
  local st = self.fight
  if not (self.page and st) then return end
  local s = self:Settings()
  if self.tabs and self.tabs.selected ~= s.mode then self.tabs:Select(s.mode) return end
  if self.chips then
    self.chips[1]:SetOn(s.dummies == 1) self.chips[2]:SetOn(s.dummies == 5)
    self.chips[1]:SetShown(st.mode ~= "heal") self.chips[2]:SetShown(st.mode ~= "heal")
  end
  self.hint:SetText(HINT[st.mode])
  local left = math.max(0, st.length - st.t)
  self.clock:SetText(string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)))
  local p = st.player
  self.hp:Set(p.hp, p.maxHp)
  self.power:Set(st.infinite and p.maxPower or p.power, p.maxPower, st.infinite and "infinite" or nil)
  local c = st.casting
  if c then
    self.cast:Set(c.s.cast - (c.ends - st.t), c.s.cast, c.s.name)
    self.cast:Show()
  else
    self.cast:Hide()
  end
  for i, row in ipairs(self.rows) do
    local u = st.units[i]
    if u then
      row:Show()
      row.name:SetText((i == st.target and "> " or "") .. u.name)
      row.bar:Set(u.hp, u.max)
      if st.mode == "heal" then
        local f = u.hp / u.max
        row.bar:SetStatusBarColor(f > 0.5 and 0.2 or 0.9, f > 0.5 and 0.75 or 0.6, 0.25)
        row.icon:SetTexture(u.you and "Interface\\Icons\\INV_Misc_Head_Human_01" or "Interface\\Icons\\INV_Shield_06")
      else
        row.bar:SetStatusBarColor(0.75, 0.2, 0.2)
        row.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_07_Black")
      end
      if row.SetBackdropBorderColor then
        if i == st.target then row:SetBackdropBorderColor(ns.Theme:Color("gold")) else row:SetBackdropBorderColor(0, 0, 0, 0) end
      end
    else
      row:Hide()
    end
  end
  local idle = not st.running and not st.done and st.t == 0
  self.startBtn:SetShown(idle)
  self.what:SetShown(idle)
  self.what:SetText(WHAT[st.mode])
  self.msg:SetText(st.done and ("Done: " .. tostring(st.why) .. ". Press R for another go.") or self.lastMsg or "")
  for i, b in ipairs(self.buttons or {}) do
    local sp = st.spells[i]
    if sp then
      local wait = S.Wait(st, i)
      local short = not st.infinite and (sp.cost or 0) > p.power
      b.shade:SetShown(wait > 0 or short or st.casting ~= nil)
      b.cd:SetText(wait > 1.5 and tostring(math.ceil(wait)) or "")
      if short then b.icon:SetVertexColor(0.5, 0.5, 1) else b.icon:SetVertexColor(1, 1, 1) end
    else
      b.shade:Hide()
      b.cd:SetText("")
    end
  end
  if st.t > 0 then
    self.result:SetText(M.Report(S.Result(st)))
  elseif #st.spells == 0 then
    self.result:SetText("None of your spells has a number in its tooltip yet (or your spellbook hasn't been read): press Read my spells again.")
  else
    self.result:SetText("Your results show here as you fight.")
  end
end

function M:OnEnable()
  self:On("PLAYER_REGEN_DISABLED", function(mod)
    if mod.arena then mod.arena:EnableKeyboard(false) end
    if mod.fight then mod.fight.running = false end
  end)
  self:On("PLAYER_REGEN_ENABLED", function(mod) if mod.page and mod.page:IsShown() then mod:Keyboard(true) end end)
end

function M:Activity()
  local st = self.fight
  if st and st.t > 0 then
    local r = S.Result(st)
    return string.format("last practice: %.0f %s per second", r.mode == "heal" and r.hps or r.dps, r.mode == "heal" and "healing" or "damage")
  end
  return "practice your keys on training dummies"
end

ns.Hub:AddTab("sim", "Practice sim", function(p) ns.Safe("sim:build", M.BuildPage, M, p) end)

ns.AddCommand("sim", "open the practice sim (dummies, tanking, healing)", function()
  if ns.Hub and ns.Hub.ShowTab then ns.Hub:ShowTab("sim") end
end)
