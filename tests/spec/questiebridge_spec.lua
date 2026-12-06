-- Quest progress shared with Questie users (Modules/QuestieWire.lua,
-- Modules/QuestieBridge.lua, 2026-12-05). The two hex strings below are bytes
-- written by Questie 12.6.5's own QuestieSerializer (run outside the game on
-- its source), so the reader is checked against the real format, including
-- Questie's 4-byte hash for a repeated string. Quest data is test data.
local T, mock = ...

local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end

-- Questie: { ver = "12.6.5", msgVer = 5, msgId = 10, rawQuestList = {
--   [100] = { id = 100, objectives = { { id = 2766, typ = "i", fin = true, ful = 10, req = 10 } } },
--   [237] = { id = 237, objectives = { { id = 3035, typ = "m", ful = 3, req = 8 }, { id = 2954, typ = "m", ful = 0, req = 238 } } },
--   [7000] = { id = 7000, objectives = { { id = 70000, typ = "o", ful = 1, req = 1, fin = true } } } } }
local QUESTIE_FULL = "210a040703766572070631322e362e35070c72617751756573744c6973740a03840a020702696484070a6f626a6563746976657314010a05070366756c2a070366696e11070269640e0ace070374797007016907037265712a0e1b580a02070269640e1b5809eac1c11f14010a05070366756c21070366696e110702696402ee011170070374797007016f0703726571210ced010a02070269640ced0109eac1c11f14020a04070269640e0bdb070374797007016d070366756c230703726571280a04070269640e0b8a070374797007016d070366756c2007037265710ced0207056d736749642a07066d736756657225"
-- Questie: { ver = "12.6.5", msgVer = 5, msgId = 12, [1] = { 2, 744, 1, 4740, 109, 4, 6, 5203, 2, 0, 111, 0, 1 } }
local QUESTIE_V2 = "210a040703766572070631322e362e3521140d220e02e8210e12848d24260e145322208f202107056d736749642c07066d736756657225"

T.describe("Questie message format", function()
  local function W()
    local game = mock.new({ class = "HUNTER", level = 20 })
    local ns = game:loadAddon()
    return ns.QuestieWire
  end

  T.it("reads Questie's own bytes, its repeated-string hash included", function()
    local w = W()
    local p = w.Deserialize(unhex(QUESTIE_FULL))
    T.ok(p, "decoded")
    T.eq(p.ver, "12.6.5")
    T.eq(p.msgId, 10)
    T.eq(p.rawQuestList[7000].objectives[1].id, 70000, "the 'objectives' key came as a hash")
    T.eq(p.rawQuestList[237].objectives[2].req, 238, "238 is escaped in the byte stream")
    T.eq(w.unknownHashes, nil)
    local kind, quests = w.Read(p)
    T.eq(kind, "update")
    T.eq(#quests, 3)
    local v2 = w.Deserialize(unhex(QUESTIE_V2))
    kind, quests = w.Read(v2)
    T.eq(kind, "update")
    T.eq(quests[1].questID, 744)
    T.eq(quests[1].objectives[1].typ, "m")
    T.eq(quests[1].objectives[1].ful, 4)
    T.eq(quests[1].objectives[1].req, 6)
    T.eq(quests[2].questID, 5203)
    T.eq(quests[2].objectives[1].typ, "o")
    T.eq(quests[2].objectives[1].id, nil, "an id of 0 is no id")
    T.ok(not quests[2].objectives[1].fin)
    T.eq(quests[2].objectives[2], nil, "a list cut short stops there")
  end)

  T.it("writes what it reads, in Questie's header", function()
    local w = W()
    local pkt = w.Packet(w.QUEST_UPDATE, { quest = w.QuestData(100, { { id = 2766, type = "item", have = 6, need = 10 } }) })
    local back = w.Deserialize(w.Serialize(pkt))
    T.eq(back.ver, "0.0.0", "never newer than anyone's Questie")
    T.eq(back.msgVer, 5)
    T.eq(back.quest.objectives[1].typ, "i")
    T.eq(back.quest.objectives[1].ful, 6)
    T.eq(back.quest.objectives[1].fin, nil, "false isn't written, like Questie")
    local s = w.Serialize({ a = 0, b = 237, c = 70000, d = 3000000000, e = 2.5, f = -12, g = string.rep("x", 300) })
    T.ok(not s:find("\0", 1, true), "no NUL byte on the wire")
    local t = w.Deserialize(s)
    T.eq(t.a, 0) T.eq(t.b, 237) T.eq(t.c, 70000) T.eq(t.d, 3000000000) T.eq(t.e, 2.5) T.eq(t.f, -12) T.eq(#t.g, 300)
    T.eq(w.Deserialize("\001\002"), nil, "garbage is refused, not thrown")
  end)

  T.it("splits and joins messages like AceComm", function()
    local w = W()
    local long = string.rep("abcdefghij", 60)
    local parts = w.Pieces(long)
    T.eq(#parts, 3)
    T.eq(parts[1]:sub(1, 1), "\001") T.eq(parts[2]:sub(1, 1), "\002") T.eq(parts[3]:sub(1, 1), "\003")
    for _, p in ipairs(parts) do T.ok(#p <= 255, #p) end
    local store, got = {}, nil
    for _, p in ipairs(parts) do got = w.Receive(store, "k", p, 0) or got end
    T.eq(got, long)
    T.eq(w.Pieces("\001x")[1], "\004\001x", "a control first byte is escaped")
    T.eq(w.Receive(store, "k", "\004\001x", 0), "\001x")
    T.eq(w.Receive(store, "z", "\003tail", 0), nil, "a last piece without its first is dropped")
  end)

  T.it("keeps quest lists in blocks Questie can take", function()
    local w = W()
    local quests = {}
    for i = 1, 20 do quests[i] = w.QuestData(1000 + i, { { id = 500 + i, type = "monster", have = 1, need = 8 } }) end
    local blocks = w.Blocks(quests)
    T.ok(#blocks > 1)
    local n = 0
    for _, b in ipairs(blocks) do
      T.ok(#w.Serialize(b) <= 200 or next(b, next(b)) == nil)
      for _ in pairs(b) do n = n + 1 end
    end
    T.eq(n, 20)
  end)
end)

-- ------------------------------------------------------------------ in a party
local function set(game, k, v) game.base[k] = v rawset(game.env, k, v) end

local function party(opts)
  opts = opts or {}
  local game = mock.new({ class = "HUNTER", level = 20, inGroup = true })
  game.units = { party1 = { name = "Krog", player = true } }
  game.questLog = { { questID = 100, title = "Solomon's Law", isComplete = false } }
  game.questObjectives = { [100] = { { text = "Shadowhide Pendant: 9/10", type = "item", numFulfilled = 9, numRequired = 10, finished = false } } }
  local ns = game:loadAddon()
  game:login()
  set(game, "IsInRaid", function() return false end)
  if opts.questie then
    set(game, "IsAddOnLoaded", function(name) return name == "Questie" end)
    if game.base.C_AddOns then game.base.C_AddOns.IsAddOnLoaded = function(name) return name == "Questie" end end
  end
  game.said = {}
  set(game, "SendChatMessage", function(text, channel) game.said[#game.said + 1] = channel .. ": " .. text end)
  set(game, "GetQuestLink", function(id) return "|cffffff00|Hquest:" .. id .. ":23|h[Solomon's Law]|h|r" end)
  game.base.C_QuestLog.IsUnitOnQuest = function(unit, id) return unit == "party1" and id == 100 end
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(6)
  return game, ns, ns.QuestieBridge, ns.QuestieWire
end

-- what Outrider sent on Questie's prefix, joined and read: { {packet, channel, target} }
local function questieSent(game, W)
  local out, store = {}, {}
  for _, m in ipairs(game.sent or {}) do
    if m.prefix == "questie" then
      local whole = W.Receive(store, tostring(m.channel) .. tostring(m.target), m.msg, 0)
      if whole then out[#out + 1] = { p = W.Deserialize(whole), channel = m.channel, target = m.target } end
    end
  end
  return out
end

local function fromKrog(game, W, packet, channel)
  for _, piece in ipairs(W.Pieces(W.Serialize(packet))) do
    game:fire("CHAT_MSG_ADDON", "questie", piece, channel or "PARTY", "Krog-Airwolf")
  end
end

T.describe("Questie users in your party", function()
  T.it("a Questie user's progress shows under your objective", function()
    local game, ns, B, W = party()
    fromKrog(game, W, W.Packet(W.QUEST_UPDATE, { quest = W.QuestData(100, { { id = 2766, type = "item", have = 6, need = 10 } }) }))
    game:advance(1)
    local lines = ns.PartyQuests:ObjectiveLines(100, "Shadowhide Pendant: 9/10")
    T.eq(lines[1], "Krog 6/10", table.concat(lines, ";"))
    T.contains(B:Activity(), "1 Questie users heard")
    fromKrog(game, W, W.Packet(W.QUEST_REMOVE, { id = 100 }))
    game:advance(1)
    T.eq(#ns.PartyQuests:ObjectiveLines(100, "Shadowhide Pendant: 9/10"), 0, "dropped quest gone")
    T.eq(#ns.Errors.list, 0, ns.Errors.list[1] and tostring(ns.Errors.list[1].msg))
  end)

  T.it("Questie's own whole-log bytes fill in the party's progress", function()
    local game, ns, B = party()
    game:fire("CHAT_MSG_ADDON", "questie", unhex(QUESTIE_FULL), "WHISPER", "Krog-Airwolf")
    game:advance(1)
    local who = ns.PartyQuests:ProgressFor(237)
    T.eq(#who, 1)
    T.eq(who[1].lines[1], "Objective 1: 3/8", "a quest you don't have, no pack")
    T.ok(ns.PartyQuests:ProgressFor(100)[1].done, "10/10 is done")
  end)

  T.it("everyone is done counts a Questie user's finished quest", function()
    local game, ns, B, W = party()
    ns.PartyQuests:Scan()
    game.questLog[1].isComplete = true
    game.questObjectives[100][1] = { text = "Shadowhide Pendant: 10/10", type = "item", numFulfilled = 10, numRequired = 10, finished = true }
    ns.PartyQuests:Scan()
    game:advance(3)
    T.eq(table.concat(game.said, "\n"):find("Everyone", 1, true), nil, "Krog not done yet")
    fromKrog(game, W, W.Packet(W.QUEST_UPDATE, { quest = W.QuestData(100, { { id = 2766, type = "item", finished = true, have = 10, need = 10 } }) }))
    game:advance(3)
    T.contains(table.concat(game.said, "\n"), "Everyone is done with")
  end)

  T.it("nothing goes out until a Questie user is heard; then your log, a request, updates and removals", function()
    local game, ns, B, W = party()
    game:fire("QUEST_LOG_UPDATE")
    game:advance(2)
    T.eq(#questieSent(game, W), 0, "no Questie user heard yet")
    fromKrog(game, W, W.Packet(W.QUEST_UPDATE, { quest = W.QuestData(100, { { type = "item", have = 2, need = 10 } }) }))
    game:advance(1)
    local sent = questieSent(game, W)
    local full, ask
    for _, s in ipairs(sent) do
      if s.p.msgId == W.FULL_QUESTLIST then full = s end
      if s.p.msgId == W.REQUEST_FULL_QUESTLIST then ask = s end
    end
    T.ok(full and ask, #sent .. " questie messages")
    T.eq(full.channel, "PARTY")
    T.eq(full.p.ver, "0.0.0")
    local q = full.p.rawQuestList[100]
    T.eq(q.objectives[1].typ, "i")
    T.eq(q.objectives[1].ful, 9)
    T.eq(q.objectives[1].req, 10)
    game.sent = {}
    game.questObjectives[100][1] = { text = "Shadowhide Pendant: 10/10", type = "item", numFulfilled = 10, numRequired = 10, finished = true }
    game:fire("QUEST_LOG_UPDATE")
    game:advance(2)
    sent = questieSent(game, W)
    T.eq(#sent, 1)
    T.eq(sent[1].p.msgId, W.QUEST_UPDATE)
    T.eq(sent[1].p.quest.objectives[1].fin, true)
    game.sent = {}
    game.questLog = {}
    game:fire("QUEST_LOG_UPDATE")
    game:advance(2)
    sent = questieSent(game, W)
    T.eq(sent[1] and sent[1].p.msgId, W.QUEST_REMOVE)
    T.eq(sent[1].p.id, 100)
  end)

  T.it("answers a Questie user's request with a whisper, once in a while", function()
    local game, ns, B, W = party()
    game.sent = {}
    fromKrog(game, W, { ver = "12.6.5", msgVer = 5, msgId = 11 })
    fromKrog(game, W, { ver = "12.6.5", msgVer = 5, msgId = 11 })
    game:advance(1)
    local sent = questieSent(game, W)
    T.eq(#sent, 1, "one reply")
    T.eq(sent[1].channel, "WHISPER")
    T.eq(sent[1].target, "Krog-Airwolf")
    T.eq(sent[1].p.msgId, W.FULL_QUESTLIST)
  end)

  T.it("sends nothing when Questie runs here, or with sending off; reads only from the group", function()
    local game, ns, B, W = party({ questie = true })
    fromKrog(game, W, W.Packet(W.QUEST_UPDATE, { quest = W.QuestData(100, { { type = "item", have = 2, need = 10 } }) }))
    game:advance(1)
    T.eq(#questieSent(game, W), 0, "Questie shares for you")
    local g2, ns2, B2, W2 = party()
    g2.sent = {}
    ns2.Slash:Run("share questie off")
    fromKrog(g2, W2, W2.Packet(W2.QUEST_UPDATE, { quest = W2.QuestData(100, { { type = "item", have = 2, need = 10 } }) }))
    g2.questObjectives[100][1].numFulfilled = 10
    g2:fire("QUEST_LOG_UPDATE")
    g2:advance(2)
    T.eq(#questieSent(g2, W2), 0)
    fromKrog(g2, W2, W2.Packet(W2.QUEST_UPDATE, { quest = W2.QuestData(100, { { type = "item", have = 3, need = 10 } }) }), "YELL")
    fromKrog(g2, W2, W2.Packet(W2.QUEST_UPDATE, { quest = W2.QuestData(100, { { type = "item", have = 3, need = 10 } }) }), "GUILD")
    g2:fire("CHAT_MSG_ADDON", "questie", "\001garbage", "PARTY", "Krog-Airwolf")
    g2:fire("CHAT_MSG_ADDON", "questie", "\003more", "PARTY", "Krog-Airwolf")
    g2:fire("CHAT_MSG_ADDON", "questie", "nonsense", "PARTY", "Krog-Airwolf")
    g2:advance(1)
    local lines = ns2.PartyQuests:ObjectiveLines(100, "Shadowhide Pendant: 9/10")
    T.eq(#lines, 1)
    T.eq(lines[1], "Krog 2/10", "the party update counts; the yell and guild 3/10 don't")
    T.contains(B2:Activity(), "2 unreadable")
    T.eq(#ns2.Errors.list, 0, ns2.Errors.list[1] and tostring(ns2.Errors.list[1].msg))
  end)
end)
