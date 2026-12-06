-- Modules/QuestieWire.lua
-- Questie's party message format, so Outrider and Questie users can see each
-- other's quest progress (Gary, 2026-12-05). Pure functions, no game calls.
-- Ported from Questie 12.6.5 (GPLv3, like Outrider; github.com/Questie/Questie):
--   Modules/Libs/QuestieSerializer.lua  the table encoding
--   Modules/QuestieStream.lua           the "1short" byte stream (no NUL bytes)
--   Libs/AceComm-3.0                    pieces of at most 255 bytes, marked
--                                       \001 first, \002 next, \003 last,
--                                       \004 escaped single message
-- Differences on purpose: Outrider writes every string out in full (Questie
-- may write a string it already sent as a 4-byte hash; both forms read the
-- same on Questie's side), and needs no `bit` library.

local _, ns = ...
local W = {}
ns.QuestieWire = W

W.PREFIX = "questie"
W.MSG_VER = 5          -- Questie's commMessageVersion (5.0); a different whole number is refused
W.VER = "0.0.0"        -- the Questie version we give: never newer, so Questie never asks its user to update
W.MAX = 255            -- AceComm's piece size
W.MAX_MESSAGE = 16384  -- refuse a message being put together past this

-- message ids (QuestieComms.lua)
W.QUEST_UPDATE = 1
W.QUEST_REMOVE = 2
W.FULL_QUESTLIST = 10
W.REQUEST_FULL_QUESTLIST = 11
W.FULL_QUESTLIST_V2 = 12
W.YELL_PROGRESS = 13
W.QUEST_UPDATE_V2 = 14

local TWO32 = 4294967296
local byte, char, floor = string.byte, string.char, math.floor

-- ------------------------------------------------------------------ hashes
-- Questie's string hash (djb2, 32 bits). Its `bit.band(x, 4294967295)` is the
-- same as x mod 2^32 here: every step stays exact in a double.
function W.Hash(s)
  if type(s) ~= "string" or #s == 0 then return 0 end
  local h = 5381
  for i = 1, #s do h = (31 * h + byte(s, i)) % TWO32 end
  return h
end

-- ------------------------------------------------------------------ stream ("1short")
-- A byte 0 goes as 238; 237 and 238 go as 237 then 1 or 2.
local CONTROL, ZERO = 237, 238

local function writer()
  local out = {}
  local s = {}
  function s.byte(v)
    v = floor(v) % 256
    if v == CONTROL then out[#out + 1] = char(CONTROL, 1)
    elseif v == ZERO then out[#out + 1] = char(CONTROL, 2)
    elseif v == 0 then out[#out + 1] = char(ZERO)
    else out[#out + 1] = char(v) end
  end
  function s.short(v) s.byte(floor(v / 256) % 256) s.byte(v % 256) end
  function s.int(v) s.byte(floor(v / 16777216) % 256) s.byte(floor(v / 65536) % 256) s.byte(floor(v / 256) % 256) s.byte(v % 256) end
  function s.long(v)
    for k = 7, 0, -1 do s.byte(floor(v / 2 ^ (8 * k)) % 256) end
  end
  function s.tiny(str) s.byte(#str) for i = 1, #str do s.byte(byte(str, i)) end end
  function s.shortString(str) s.short(#str) for i = 1, #str do s.byte(byte(str, i)) end end
  function s.save() return table.concat(out) end
  return s
end

local function reader(bin)
  local raw, p = { byte(bin, 1, -1) }, 1
  local s = {}
  local function rawByte()
    local v = raw[p]
    if v == nil then error("end of message", 0) end
    p = p + 1
    return v
  end
  function s.byte()
    local v = rawByte()
    if v == ZERO then return 0 end
    if v == CONTROL then
      local k = rawByte()
      if k == 1 then return CONTROL elseif k == 2 then return ZERO end
      error("bad escape", 0)
    end
    return v
  end
  function s.short() return s.byte() * 256 + s.byte() end
  function s.int() return ((s.byte() * 256 + s.byte()) * 256 + s.byte()) * 256 + s.byte() end
  function s.long()
    local v = 0
    for _ = 1, 8 do v = v * 256 + s.byte() end
    return v
  end
  local function str(n)
    local t = {}
    for i = 1, n do t[i] = char(s.byte()) end
    return table.concat(t)
  end
  function s.tiny() return str(s.byte()) end
  function s.shortString() return str(s.short()) end
  return s
end

-- ------------------------------------------------------------------ floats (IEEE single)
local function floatToInt(n)
  if n ~= n then return 0xFF880000 end
  local sign = 0
  if n < 0 then sign, n = 0x80, -n end
  local mant, expo = math.frexp(n)
  if mant == math.huge or expo > 0x80 then return (sign + 0x7F) * 16777216 + 0x800000 end
  if (mant == 0 and expo == 0) or expo < -0x7E then return sign * 16777216 end
  expo = expo + 0x7E
  mant = floor((mant * 2 - 1) * math.ldexp(0.5, 24))
  return (sign + floor(expo / 2)) * 16777216 + ((expo % 2) * 0x80 + floor(mant / 0x10000)) * 65536
    + (floor(mant / 0x100) % 0x100) * 256 + mant % 0x100
end

local function intToFloat(v)
  local b1, b2 = floor(v / 16777216) % 256, floor(v / 65536) % 256
  local b3, b4 = floor(v / 256) % 256, v % 256
  local sign = b1 > 0x7F and -1 or 1
  local expo = (b1 % 0x80) * 2 + floor(b2 / 0x80)
  local mant = ((b2 % 0x80) * 0x100 + b3) * 0x100 + b4
  if mant == 0 and expo == 0 then return sign * 0 end
  if expo == 0xFF then return mant == 0 and sign * math.huge or 0 / 0 end
  return sign * math.ldexp(1 + mant / 0x800000, expo - 0x7F)
end

-- ------------------------------------------------------------------ serializer
local function isArray(t)
  local i = 0
  for k in pairs(t) do
    i = i + 1
    if i ~= k then return false end
  end
  return true
end

local writeValue

local function writeNumber(s, v)
  local _, fract = math.modf(v)
  if fract ~= 0 then s.byte(6) s.int(floatToInt(v)) return end
  local sign = 0
  if v < 0 then v, sign = -v, 1 end
  if v > 2147483646 then s.byte(4 + sign) s.long(v)
  elseif v < 222 and sign == 0 then s.byte(32 + v)
  elseif v < 255 then s.byte(12 + sign) s.byte(v)
  elseif v < 65530 then s.byte(14 + sign) s.short(v)
  else s.byte(2 + sign) s.int(v) end
end

local function writeTable(s, t, depth)
  if depth > 100 then return end
  local count = 0
  for k, v in pairs(t) do if k and v then count = count + 1 end end
  if isArray(t) then
    if count > 65530 then s.byte(22) s.int(count)
    elseif count > 254 then s.byte(21) s.short(count)
    else s.byte(20) s.byte(count) end
    for _, v in ipairs(t) do writeValue(s, v, depth) end
  else
    if count > 254 then s.byte(11) s.short(count) else s.byte(10) s.byte(count) end
    for k, v in pairs(t) do
      if k and v then
        writeValue(s, k, depth + 1)
        writeValue(s, v, depth + 1)
      end
    end
  end
end

writeValue = function(s, v, depth)
  local ty = type(v)
  if ty == "number" then writeNumber(s, v)
  elseif ty == "string" then
    if #v > 254 then s.byte(8) s.shortString(v) else s.byte(7) s.tiny(v) end
  elseif ty == "boolean" then s.byte(v and 17 or 16)
  elseif ty == "table" then writeTable(s, v, depth or 0)
  else s.byte(1) end
end

-- QuestieSerializer:Serialize(tab): the value goes in as { [1] = tab }
function W.Serialize(tab)
  local s = writer()
  s.byte(33)             -- key 1 (a number under 222 is its own type byte)
  writeValue(s, tab, 0)
  return s.save()
end

local function deserialize(data)
  local s = reader(data)
  local hashes = {}
  local function remember(v)
    if type(v) ~= "string" then return end
    local h = W.Hash(v)
    if hashes[h] == nil then hashes[h] = v end
  end
  local readObject
  local function readTable(n)
    local t = {}
    for _ = 1, n do
      local k = readObject()
      remember(k)
      local v = readObject()
      remember(v)
      if k ~= nil then t[k] = v end
    end
    return t
  end
  local function readArray(n)
    local t = {}
    for i = 1, n do
      local v = readObject()
      remember(v)
      t[i] = v
    end
    return t
  end
  local R = {
    [1] = function() return nil end,
    [2] = function() return s.int() end,
    [3] = function() return -s.int() end,
    [4] = function() return s.long() end,
    [5] = function() return -s.long() end,
    [6] = function() return intToFloat(s.int()) end,
    [7] = function() return s.tiny() end,
    [8] = function() return s.shortString() end,
    [9] = function()
      local h = s.int()
      if hashes[h] == nil then W.unknownHashes = (W.unknownHashes or 0) + 1 end
      return hashes[h]
    end,
    [10] = function() return readTable(s.byte()) end,
    [11] = function() return readTable(s.short()) end,
    [12] = function() return s.byte() end,
    [13] = function() return -s.byte() end,
    [14] = function() return s.short() end,
    [15] = function() return -s.short() end,
    [16] = function() return false end,
    [17] = function() return true end,
    [18] = function() return nil end,
    [19] = function() return nil end,
    [20] = function() return readArray(s.byte()) end,
    [21] = function() return readArray(s.short()) end,
    [22] = function() return readArray(s.int()) end,
  }
  readObject = function()
    local ty = s.byte()
    if ty > 31 then return ty - 32 end
    local f = R[ty]
    if not f then error("unknown type " .. ty, 0) end
    return f()
  end
  return readTable(1)[1]
end

-- nil and a reason when the message can't be read
function W.Deserialize(data)
  if type(data) ~= "string" or data == "" then return nil, "empty" end
  local ok, v = pcall(deserialize, data)
  if not ok then return nil, tostring(v) end
  return v
end

-- ------------------------------------------------------------------ AceComm pieces
-- A message as the pieces AceComm would send it in.
function W.Pieces(text)
  local max = W.MAX
  local force
  if text:find("^[\001-\009]") then
    if #text + 1 > max then force = true else text = "\004" .. text end
  end
  if not force and #text <= max then return { text } end
  max = max - 1
  local out, pos = { "\001" .. text:sub(1, max) }, 1 + max
  while pos + max <= #text do
    out[#out + 1] = "\002" .. text:sub(pos, pos + max - 1)
    pos = pos + max
  end
  out[#out + 1] = "\003" .. text:sub(pos)
  return out
end

-- Puts pieces back together. Returns the whole message when one is complete.
-- `store` keeps half-received messages: store[key] = { parts, size, t }.
function W.Receive(store, key, msg, now)
  if type(msg) ~= "string" then return nil end
  local control, rest = msg:match("^([\001-\009])(.*)$")
  if not control then return msg end
  if control == "\004" then return rest end
  if control == "\001" then
    store[key] = { parts = { rest }, size = #rest, t = now }
    return nil
  end
  local p = store[key]
  if not p then return nil end   -- a piece without its start: dropped, like AceComm
  p.parts[#p.parts + 1] = rest
  p.size, p.t = p.size + #rest, now
  if p.size > W.MAX_MESSAGE then store[key] = nil return nil end
  if control == "\002" then return nil end
  if control == "\003" then
    store[key] = nil
    return table.concat(p.parts)
  end
  return nil -- an unknown control (a future AceComm): ignored, like AceComm does
end

-- ------------------------------------------------------------------ packets
-- Questie's packet header, then the fields of one message type.
function W.Packet(msgId, fields)
  local p = { ver = W.VER, msgVer = W.MSG_VER, msgId = msgId }
  for k, v in pairs(fields or {}) do p[k] = v end
  return p
end

-- A quest as Questie sends it: { id, objectives = { [i] = {id, typ, fin, ful, req} } }
-- from objectives { {id, type ("monster"...), finished, have, need} }.
function W.QuestData(questID, objectives)
  local q = { id = questID, objectives = {} }
  for i, o in ipairs(objectives or {}) do
    q.objectives[i] = { id = o.id or 0, typ = (o.type or "m"):sub(1, 1), fin = o.finished and true or false,
      ful = o.have or 0, req = o.need or 0 }
  end
  return q
end

-- Normalised quest progress from any Questie message:
-- returns a list of { questID, objectives = { [i] = {id, typ, ful, req, fin} } },
-- and a list of removed quest IDs.
local function fromV1(q)
  if type(q) ~= "table" or type(q.id) ~= "number" or type(q.objectives) ~= "table" then return nil end
  local objs = {}
  for i, o in pairs(q.objectives) do
    if type(i) == "number" and type(o) == "table" then
      local ful, req = tonumber(o.ful) or 0, tonumber(o.req) or 0
      objs[i] = { id = tonumber(o.id), typ = type(o.typ) == "string" and o.typ or nil, ful = ful, req = req,
        fin = o.fin == true or (req > 0 and ful >= req) }
    end
  end
  return { questID = q.id, objectives = objs }
end

-- V2 flat lists: questId, count, then id, type byte, have, need per objective
-- (`withClass`: a class index follows the count, as in the yell message).
local function fromV2(list, offset, withClass)
  local id, n = list[offset], list[offset + 1]
  if type(id) ~= "number" or type(n) ~= "number" then return nil, nil end
  offset = offset + (withClass and 3 or 2)
  local objs, i = {}, 0
  while i < n and list[offset + 1] ~= nil do
    i = i + 1
    local ful, req = tonumber(list[offset + 2]) or 0, tonumber(list[offset + 3]) or 0
    local typ = tonumber(list[offset + 1])
    local oid = tonumber(list[offset])
    objs[i] = { id = oid ~= 0 and oid or nil, typ = typ and typ > 0 and typ < 256 and char(typ) or nil,
      ful = ful, req = req, fin = req > 0 and ful >= req }
    offset = offset + 4
  end
  return { questID = id, objectives = objs }, offset
end

-- What a received packet says: kind ("update", "remove", "request") and data.
function W.Read(p)
  if type(p) ~= "table" or type(p.msgId) ~= "number" then return nil end
  if type(p.msgVer) ~= "number" or floor(p.msgVer) ~= W.MSG_VER then return nil, "version" end
  local id = p.msgId
  if id == W.QUEST_UPDATE then
    local q = fromV1(p.quest)
    return q and "update", q and { q } or nil
  elseif id == W.QUEST_REMOVE then
    return type(p.id) == "number" and "remove" or nil, p.id
  elseif id == W.FULL_QUESTLIST then
    local out = {}
    for _, q in pairs(type(p.rawQuestList) == "table" and p.rawQuestList or {}) do
      local r = fromV1(q)
      if r then out[#out + 1] = r end
    end
    return "update", out
  elseif id == W.REQUEST_FULL_QUESTLIST then
    return "request", p.ver
  elseif id == W.FULL_QUESTLIST_V2 then
    local list, out = p[1], {}
    if type(list) ~= "table" or type(list[1]) ~= "number" then return nil end
    local offset = 2
    for _ = 1, math.min(list[1], 200) do
      local q
      q, offset = fromV2(list, offset, false)
      if not q then break end
      out[#out + 1] = q
    end
    return "update", out
  elseif id == W.QUEST_UPDATE_V2 then
    local q = type(p[1]) == "table" and fromV2(p[1], 1, false) or nil
    return q and "update", q and { q } or nil
  end
  return nil
end

-- Full quest lists split the way Questie splits them: each block's
-- serialized list stays within 200 bytes (room for the header and pieces).
function W.Blocks(quests)
  local blocks, cur, n = {}, {}, 0
  for _, q in ipairs(quests) do
    cur[q.id] = q
    n = n + 1
    if #W.Serialize(cur) > 200 and n > 1 then
      cur[q.id] = nil
      blocks[#blocks + 1] = cur
      cur, n = { [q.id] = q }, 1
    end
  end
  if n > 0 then blocks[#blocks + 1] = cur end
  return blocks
end
