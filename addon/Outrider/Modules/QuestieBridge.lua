-- Modules/QuestieBridge.lua
-- Quest progress shared with Questie users in your group, both ways (Gary,
-- 2026-12-05: "people using Questie can see and share our quests and vice
-- versa"). Speaks Questie's own party messages (prefix "questie", format in
-- Modules/QuestieWire.lua):
--   reading  a Questie user's quest updates, removals and whole quest log
--            become party progress in Outrider (PartyQuests): "Krog 6/10"
--            under your objectives in the tracker and in mob/item tooltips,
--            and "everyone is done" counts them
--   sending  only once a Questie user in your group has been heard: your
--            whole log then (and a request for theirs), afterwards a changed
--            quest as an update and a dropped one as a removal, so the
--            Questie user sees your progress in Questie's tooltips; their
--            request for your log is answered by whisper
-- A group without Questie users gets nothing. Group only (PARTY, RAID up to
-- 15 like Questie, a WHISPER reply to a Questie user in the group), hard rule
-- 10: never Questie's YELL or its public channel. Nothing is sent when Questie
-- itself runs on this PC (it already shares), or with `send` off
-- (/ride share questie off). Objective IDs (mob, item, object) come from the
-- quest pack (QuestieDB, unverified); an objective without one goes as 0,
-- which Questie reads as "no tooltip target".

local _, ns = ...
local C = ns.Compat
local W = ns.QuestieWire
local M = ns:NewModule("QuestieBridge", {
  title = "Quest sharing with Questie users",
  phase = "P8",
  order = 93,
  defaults = { read = true, send = true },
})
ns.QuestieBridge = M

M.EXPIRE = 30          -- seconds a half-received message waits for its next piece
M.REPLY_GAP = 10       -- one whole-log reply per Questie user per this many seconds
M.MAX_GROUP = 15       -- Questie doesn't share in bigger raids
M.MAX_UPDATES = 6      -- more changed quests than this at once go as the whole log
local READ_FROM = { PARTY = true, RAID = true, WHISPER = true, INSTANCE_CHAT = true }
local KIND = { m = "npc", i = "item", o = "object" }

local function readable(v) return v ~= nil and C.Readable(v) and v or nil end
local function now() return GetTime and GetTime() or time() end
local function short(name)
  if type(name) ~= "string" then return nil end
  return (name:match("^([^%-]+)") or name):lower()
end

function M:OnInitialize()
  self.store = {}        -- half-received messages, "sender|channel" -> pieces
  self.sent = nil        -- questID -> signature of what Questie users last got
  self.replied = {}      -- sender -> time of our last whole-log reply
  self.heard = {}        -- short name -> true (logged once a session)
  self.peers = {}        -- short name -> true: Questie users heard in this group
  self.stats = { got = 0, bad = 0, out = 0 }
end

-- ------------------------------------------------------------------ group
function M.Channel()
  if readable(C.Call("IsInRaid")) then
    local n = tonumber(readable(C.Call("GetNumGroupMembers"))) or 0
    if n > M.MAX_GROUP then return nil end
    return "RAID"
  end
  if readable(C.Call("IsInGroup")) then return "PARTY" end
  return nil
end

function M.QuestieHere()
  local loaded = C.Resolve("C_AddOns.IsAddOnLoaded") or rawget(_G, "IsAddOnLoaded")
  if type(loaded) ~= "function" then return false end
  local ok, on = pcall(loaded, "Questie")
  return ok and on and true or false
end

function M:CanSend()
  return self:Settings().send and not M.QuestieHere() and ns.Comm and ns.Comm.enabled and M.Channel() ~= nil
    and next(self.peers) ~= nil
end

-- ------------------------------------------------------------------ your quests
-- An objective's mob, item or object ID from the quest pack, matched by kind
-- and by its name appearing in the objective text; 0 when unknown.
function M.ObjectiveId(questID, typ, text)
  local QO = ns.QuestObjectives
  local pack = QO and QO.Pack and QO:Pack()
  local e = pack and pack.quests and pack.quests[questID]
  if not e or type(text) ~= "string" then return 0 end
  local want, low = KIND[typ], text:lower()
  for _, o in ipairs(e[3] or {}) do
    local kind, id, label = o[1], o[2], o[3]
    if kind == want then
      local src = kind == "npc" and pack.npcs and pack.npcs[id] or kind == "object" and pack.objects and pack.objects[id]
        or kind == "item" and pack.items and pack.items[id]
      local name = label or (src and src[1])
      if type(name) == "string" and name ~= "" and low:find(name:lower(), 1, true) then return id end
    end
  end
  return 0
end

-- your quest log as Questie quest data: { {id, objectives = {...}} }
function M:MyQuests()
  local out = {}
  local n = tonumber(readable(C.Call("C_QuestLog.GetNumQuestLogEntries"))) or 0
  local info = C.Resolve("C_QuestLog.GetInfo")
  local objs = C.Resolve("C_QuestLog.GetQuestObjectives")
  if type(info) ~= "function" or type(objs) ~= "function" then return out end
  for i = 1, math.min(n, 60) do
    local ok, q = pcall(info, i)
    local id = ok and type(q) == "table" and not readable(q.isHeader) and tonumber(readable(q.questID))
    if id then
      local list = {}
      local ok2, o = pcall(objs, id)
      for _, e in ipairs(ok2 and type(o) == "table" and o or {}) do
        if type(e) == "table" then
          local text = readable(e.text) or ""
          local have, need = tonumber(readable(e.numFulfilled)), tonumber(readable(e.numRequired))
          if not (have and need and need > 0) then
            local a, b = text:match("(%d+)%s*/%s*(%d+)")
            have, need = tonumber(a), tonumber(b)
          end
          local flag = readable(e.finished)
          local finished = (have and need and need > 0) and have >= need or flag == true or flag == 1
          if not (have and need) then have, need = finished and 1 or 0, 1 end
          local typ = (type(readable(e.type)) == "string" and e.type ~= "" and e.type or "event"):sub(1, 1)
          list[#list + 1] = { id = M.ObjectiveId(id, typ, text), type = typ, finished = finished, have = have, need = need }
        end
      end
      out[#out + 1] = W.QuestData(id, list)
    end
  end
  return out
end

local function signature(q)
  local t = {}
  for i, o in ipairs(q.objectives) do t[i] = o.ful .. "/" .. o.req end
  return table.concat(t, ",")
end

-- ------------------------------------------------------------------ sending
function M:Send(packet, channel, target)
  local ok, text = pcall(W.Serialize, packet)
  if not ok then self:Warn("could not write a Questie message: %s", tostring(text)) return false end
  local sent = ns.Comm:SendRaw(W.PREFIX, W.Pieces(text), channel, target)
  if sent then self.stats.out = self.stats.out + 1 end
  return sent
end

function M:SendLog(channel, target, quests)
  quests = quests or self:MyQuests()
  local n = 0
  for _, block in ipairs(W.Blocks(quests)) do
    if self:Send(W.Packet(W.FULL_QUESTLIST, { rawQuestList = block }), channel, target) then n = n + 1 end
  end
  self:Debug("sent your %d quests to Questie users on %s (%d messages)", #quests, tostring(target or channel), n)
  return n
end

-- After a quest log change: changed quests as updates, dropped ones as removals.
function M:Scan()
  local quests = self:MyQuests()
  local now_, changed, removed = {}, {}, {}
  for _, q in ipairs(quests) do
    now_[q.id] = signature(q)
    if self.sent and self.sent[q.id] ~= now_[q.id] then changed[#changed + 1] = q end
  end
  for id in pairs(self.sent or {}) do if not now_[id] then removed[#removed + 1] = id end end
  local first = self.sent == nil
  self.sent = now_
  if first or not self:CanSend() then return end
  local channel = M.Channel()
  if #changed > M.MAX_UPDATES then
    self:SendLog(channel, nil, quests)
  else
    for _, q in ipairs(changed) do self:Send(W.Packet(W.QUEST_UPDATE, { quest = q }), channel) end
  end
  for _, id in ipairs(removed) do self:Send(W.Packet(W.QUEST_REMOVE, { id = id }), channel) end
end

-- Left the group: forget who runs Questie (a new group announces itself).
function M:OnRoster()
  if not M.Channel() then self.peers = {} end
end

-- ------------------------------------------------------------------ reading
function M:Sweep(t)
  for k, p in pairs(self.store) do
    if t - (p.t or 0) > M.EXPIRE then self.store[k] = nil end
  end
end

function M:OnMessage(_, prefix, msg, channel, sender)
  if prefix ~= W.PREFIX or not self:Settings().read then return end
  msg, channel, sender = readable(msg), readable(channel), readable(sender)
  if type(msg) ~= "string" or type(sender) ~= "string" or not READ_FROM[channel] then return end
  local me = short(readable(C.Call("UnitName", "player")))
  if short(sender) == me then return end
  local t = now()
  self:Sweep(t)
  local whole = W.Receive(self.store, sender .. "|" .. channel, msg, t)
  if not whole then return end
  local packet, why = W.Deserialize(whole)
  local kind, data
  if packet then kind, data = W.Read(packet) end
  if not kind then
    self.stats.bad = self.stats.bad + 1
    self:Debug("unreadable Questie message from %s (%s)", sender, tostring(why or (packet and packet.msgVer) or "?"))
    return
  end
  self.stats.got = self.stats.got + 1
  local who = short(sender)
  if not self.heard[who] then
    self.heard[who] = true
    self:Info("Questie user %s shares quest progress", sender)
  end
  if channel ~= "WHISPER" and not self.peers[who] and M.Channel() then
    self.peers[who] = true
    -- first word from this Questie user: your log to the group, and theirs asked
    -- for (a request already asks for ours, answered below)
    if kind ~= "request" and self:CanSend() then
      self:SendLog(M.Channel())
      self:Send(W.Packet(W.REQUEST_FULL_QUESTLIST), M.Channel())
    end
  end
  if kind == "update" then
    for _, q in ipairs(data) do self:Apply(who, q) end
  elseif kind == "remove" then
    self:Remove(who, data)
  elseif kind == "request" then
    local last = self.replied[sender]
    if self.peers[who] and self:CanSend() and (not last or t - last >= M.REPLY_GAP) then
      self.replied[sender] = t
      self:SendLog("WHISPER", sender)
    end
  end
  ns.Throttle("questiebridge:changed", 0.5, function()
    if ns.PartyQuests and ns.PartyQuests.CheckEveryone then ns.PartyQuests:CheckEveryone() end
    ns.Events:Fire("OTR_PARTY_PROGRESS")
  end)
end

function M:Member(who)
  local PQ = ns.PartyQuests
  if not PQ or not PQ.Member then return nil end
  local m = PQ:Member(who)
  m.questie = true
  m.qprog = m.qprog or {}
  return m
end

function M:Apply(who, q)
  local m = self:Member(who)
  if not m then return end
  m.qprog[q.questID] = q.objectives
  local all, n = true, 0
  for _, o in pairs(q.objectives) do
    n = n + 1
    if not o.fin then all = false end
  end
  if n > 0 then m.done[q.questID] = all or nil end
end

function M:Remove(who, questID)
  local m = self:Member(who)
  if m then m.qprog[questID] = nil end
end

-- ------------------------------------------------------------------ module
function M:OnEnable()
  C.Call("C_ChatInfo.RegisterAddonMessagePrefix", W.PREFIX)
  self:On("CHAT_MSG_ADDON", self.OnMessage)
  self:On("QUEST_LOG_UPDATE", function(mod) ns.Throttle("questiebridge:scan", 1, function() mod:Scan() end) end)
  self:On("GROUP_ROSTER_UPDATE", function(mod) ns.Throttle("questiebridge:roster", 3, function() mod:OnRoster() end) end)
  self:On("PLAYER_ENTERING_WORLD", function(mod) mod:Scan() mod:OnRoster() end)
end

function M:Activity()
  local n = 0
  for _ in pairs(self.heard or {}) do n = n + 1 end
  return string.format("Questie sharing: %d Questie users heard, %d messages read, %d unreadable, %d sent%s",
    n, self.stats.got, self.stats.bad, self.stats.out,
    M.QuestieHere() and " (Questie runs here, so it shares for you)" or (self:Settings().send and "" or " (sending off)"))
end
