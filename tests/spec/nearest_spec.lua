-- POI capture (P3-06) and Nearest (P3-07). Positions are test data.
local T, mock = ...

local function session(opts)
  local game = mock.new(opts)
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game.units = {}
  return game, ns
end

local function talk(game, id, name, event, x, y)
  game.opts.x, game.opts.y = x, y
  game.units.npc = { guid = "Creature-0-5250-0-777-" .. id .. "-00000001", name = name }
  game:fire(event)
end

T.describe("poi capture and nearest", function()
  T.it("records vendors (with repair), flight masters, spirit healers and mailboxes", function()
    local game, ns = session()
    game.canRepair = true
    talk(game, 6001, "Smith", "MERCHANT_SHOW", 0.40, 0.40)
    talk(game, 6002, "Flyer", "TAXIMAP_OPENED", 0.60, 0.60)
    talk(game, 6003, "Spirit Healer", "CONFIRM_XP_LOSS", 0.20, 0.20)
    game.units.npc = nil
    game.opts.x, game.opts.y = 0.5, 0.5
    game:fire("MAIL_SHOW")
    T.eq(ns.POI:Count("vendor"), 1)
    T.eq(ns.POI:Count("repair"), 1)
    T.eq(ns.POI:Count("flight_master"), 1)
    T.eq(ns.POI:Count("spirit_healer"), 1)
    T.eq(ns.POI:Count("mailbox"), 1)
    local v = ns.db.global.pois["npc-6001-vendor"]
    T.eq(v.faction, "Horde")
    T.eq(v.verified, false)
  end)

  T.it("repeat visits average the position", function()
    local game, ns = session()
    talk(game, 6001, "Smith", "MERCHANT_SHOW", 0.40, 0.40)
    talk(game, 6001, "Smith", "MERCHANT_SHOW", 0.42, 0.40)
    T.ok(math.abs(ns.db.global.pois["npc-6001-vendor"].x - 0.41) < 1e-9)
  end)

  T.it("/ride near picks the closest one and sets a waypoint", function()
    local game, ns = session()
    talk(game, 6011, "Far Healer", "CONFIRM_XP_LOSS", 0.90, 0.90)
    talk(game, 6012, "Near Healer", "CONFIRM_XP_LOSS", 0.30, 0.30)
    game.opts.x, game.opts.y = 0.35, 0.35
    game:slash("near spirit")
    T.eq(ns.Waypoints.current.title, "Near Healer")
    T.contains(game:chatText(), "Near Healer, 71 yards")
  end)

  T.it("Forever's trainer titles: a Medic teaches first aid, riding trainers are found", function()
    local _, ns = session()
    local N = ns.Nearest
    local ctx = { want = "trainer", what = "first aid", level = 8 }
    T.ok(N.Fits({ kind = "trainer", title = "Medic", name = "Melasa Fairmend" }, "trainer:first aid", ctx), "Medic")
    T.ok(N.Fits({ kind = "trainer", title = "First Aid Trainer" }, "trainer:first aid", ctx))
    T.ok(not N.Fits({ kind = "trainer", title = "Herbalist" }, "trainer:first aid", ctx))
    local ride = { want = "trainer", what = "riding", level = 20 }
    T.ok(N.Fits({ kind = "trainer", title = "Stablemaster and Riding Trainer" }, "trainer:riding", ride), "riding")
    local bs = { want = "trainer", what = "blacksmithing", level = 20 }
    T.ok(not N.Fits({ kind = "trainer", title = "Weaponsmith" }, "trainer:blacksmithing", bs), "specialization only")
    T.ok(N.Fits({ kind = "trainer", title = "Expert Leathercrafter" }, "trainer:leatherworking:2",
      { want = "trainer", what = "leatherworking", rank = 2, level = 30 }), "Leathercrafter, Expert covers Journeyman")
    -- class trainers by the class word in the title
    local priest = { want = "trainer", cls = "priest", level = 20 }
    T.ok(N.Fits({ kind = "trainer", title = "High Priest" }, "class_trainer", priest), "High Priest")
    T.ok(N.Fits({ kind = "trainer", title = "Priest Trainer" }, "class_trainer", priest))
    T.ok(not N.Fits({ kind = "trainer", title = "Mage Trainer" }, "class_trainer", priest))
    local mage = { want = "trainer", cls = "mage", level = 20 }
    T.ok(N.Fits({ kind = "trainer", title = "Master Mage" }, "class_trainer", mage), "Master Mage")
    T.ok(not N.Fits({ kind = "trainer", title = "Mageweaver" }, "class_trainer", mage), "whole words only")
    T.ok(N.Fits({ kind = "trainer", title = "Grand Master Rogue" }, "class_trainer", { want = "trainer", cls = "rogue", level = 20 }))
    T.ok(not N.Fits({ kind = "trainer", title = "Shaman Trainer", note = "teaches up to level 6" }, "class_trainer",
      { want = "trainer", cls = "shaman", level = 20 }), "a starter trainer past its level stays out")
  end)

  T.it("an NPC you bought from is still found as a trainer (Nyalah Brightfire, Cook, 2026-11-27)", function()
    local _, ns = session()
    local mapID, x, y = ns.Compat.PlayerPosition("player")
    ns.db.global.pois["npc-257006-vendor"] = { kind = "vendor", title = "Cook", name = "Nyalah Brightfire", mapID = mapID, x = x, y = y }
    ns.NPCPack.raw = { [mapID] = { { 257006, "trainer", x, y, "Nyalah Brightfire", "Cook", nil, nil } } }
    local p = ns.Nearest:Find("trainer:cooking")
    T.ok(p, "found")
    T.eq(p and p.name, "Nyalah Brightfire")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("none on this continent: the quickest one elsewhere, or names them when the way isn't known", function()
    local game, ns = session()
    ns.db.global.pois["far"] = { kind = "trainer", title = "Medic", name = "Far Medic", mapID = 1, x = 0.5, y = 0.5, faction = "Horde" }
    local here = ns.Waypoints.WorldPos
    ns.Waypoints.WorldPos = function(mapID, x, y)
      local c, wx, wy = here(mapID, x, y)
      if mapID == 1 then return 99, 100, 100 end -- another continent
      return c, wx, wy
    end
    ns.Travel.enabled = true
    ns.Travel.Prepare = function() return {} end
    ns.Travel.TimeTo = function() return nil end
    local p, msg = ns.Nearest:Find("trainer:first aid")
    T.eq(p, nil)
    T.contains(msg, "known elsewhere: Far Medic")
    T.contains(msg, "doesn't know the way")
    ns.Travel.TimeTo = function() return 600 end
    local ok, text = ns.Nearest:Go("trainer:first aid")
    T.ok(ok)
    T.contains(text, "No first aid trainer here. Nearest: Far Medic")
    T.contains(text, "about 10 min away")
    T.eq(ns.Waypoints.current.title, "Far Medic")
    ns.Waypoints.WorldPos = here
    T.eq(#ns.Errors.list, 0)
    T.ok(game)
  end)

  T.it("other-faction places are skipped; unknown kinds say so", function()
    local game, ns = session()
    talk(game, 6021, "Ally Flyer", "TAXIMAP_OPENED", 0.5, 0.5)
    ns.db.global.pois["npc-6021-flight_master"].faction = "Alliance"
    game:slash("near flight")
    T.contains(game:chatText(), "no flight master known")
    T.eq(ns.Waypoints.current, nil)
  end)

  T.it("dying never guesses the nearest spirit healer; manual /ride near still works", function()
    local game, ns = session()
    talk(game, 6012, "Near Healer", "CONFIRM_XP_LOSS", 0.30, 0.30)
    game:fire("PLAYER_DEAD")
    T.eq(ns.Waypoints.current, nil, "nearest healer is not necessarily the corpse or respawn point")
    game:slash("near spirit")
    T.eq(ns.Waypoints.current.title, "Near Healer")
    T.eq(#ns.Errors.list, 0)
  end)
end)

T.describe("poi backfill", function()
  T.it("NPC visits recorded by Discovery become places at login", function()
    local game = mock.new()
    local ns = game:loadAddon()
    game:login()
    ns.db.global.discovered.npcs[6101] = { name = "Old Banker", quality = "interact", mapID = 1412, x = 0.5, y = 0.5, roles = { "gossip", "banker" } }
    ns.db.global.discovered.npcs[6102] = { name = "Seen Only", quality = "mouseover", mapID = 1412, x = 0.5, y = 0.5, roles = { "vendor" } }
    local sv = game:logout()
    local g2 = mock.new({ savedVariables = sv })
    local ns2 = g2:loadAddon()
    g2:login()
    T.ok(ns2.db.global.pois["npc-6101-bank"])
    T.eq(ns2.db.global.pois["npc-6102-vendor"], nil, "a mouseover position is not good enough for a place")
  end)
end)

T.describe("place details", function()
  T.it("vendors record their title and what they sell; tooltips show both", function()
    local game, ns = session()
    game.merchant = { 9001, 9002, 9003 }
    game.itemClass = { [9001] = 6, [9002] = 6, [9003] = 0 }
    game.opts.x, game.opts.y = 0.47, 0.37
    game.units.npc = { guid = "Creature-0-5250-0-777-6201-00000001", name = "Bow Seller", title = "Bowyer" }
    game:fire("MERCHANT_SHOW")
    game:advance(1)
    local p = ns.db.global.pois["npc-6201-vendor"]
    T.eq(p.title, "Bowyer")
    T.same(p.goods, { "ammo", "food & potions" })
    local first, second = ns.POI.Describe(p, "Vendor")
    T.eq(first, "Vendor (Bowyer)")
    T.eq(second, "Sells: ammo, food & potions")
    local M = ns.Modules:Get("MinimapPins")
    game.opts.x = 0.51 -- step away: places right under the arrow are hidden
    M:Update()
    local d = M.used[1]
    d.__scripts.OnEnter(d)
    T.contains(game.env.GameTooltip.__lines[2], "Vendor (Bowyer)")
    T.eq(game.env.GameTooltip.__lines[3], "Sells: ammo, food & potions")
  end)

  T.it("trainers keep what they train", function()
    local game, ns = session()
    game.units.npc = { guid = "Creature-0-5250-0-777-6202-00000001", name = "Teacher", title = "Hunter Trainer" }
    game:fire("TRAINER_SHOW")
    T.eq(ns.POI.Describe(ns.db.global.pois["npc-6202-trainer"], "Trainer"), "Trainer (Hunter Trainer)")
  end)

  T.it("NPCs without a title just show the kind", function()
    local game, ns = session()
    game.units.npc = { guid = "Creature-0-5250-0-777-6203-00000001", name = "Plain" }
    game:fire("BANKFRAME_OPENED")
    T.eq(ns.db.global.pois["npc-6203-bank"].title, nil)
  end)
end)

T.describe("gossip NPCs", function()
  T.it("innkeepers and guild masters are recorded from their title when you talk to them", function()
    local game, ns = session()
    game.units.npc = { guid = "Creature-0-5250-0-777-6301-00000001", name = "Inn Lady", title = "Innkeeper" }
    game:fire("GOSSIP_SHOW")
    game.units.npc = { guid = "Creature-0-5250-0-777-6302-00000001", name = "Guild Guy", title = "Guild Master" }
    game:fire("GOSSIP_SHOW")
    game.units.npc = { guid = "Creature-0-5250-0-777-6303-00000001", name = "Random", title = "Fisherman" }
    game:fire("GOSSIP_SHOW")
    T.eq(ns.POI:Count("innkeeper"), 1)
    T.eq(ns.POI:Count("guild_master"), 1)
    T.eq(ns.POI:Count(), 2, "untitled-role NPCs are not places")
    game:slash("near inn")
    T.eq(ns.Waypoints.current.title, "Inn Lady")
  end)

  T.it("setting your hearthstone also records the innkeeper", function()
    local game, ns = session()
    game.units.npc = { guid = "Creature-0-5250-0-777-6304-00000001", name = "Inn Lady 2" }
    game:fire("CONFIRM_BINDER")
    T.eq(ns.POI:Count("innkeeper"), 1)
  end)
end)

T.describe("title backfill", function()
  T.it("an innkeeper talked to earlier becomes a place at login", function()
    local game = mock.new()
    local ns = game:loadAddon()
    game:login()
    ns.db.global.discovered.npcs[6401] = { name = "Old Inn", title = "Innkeeper", quality = "interact", mapID = 1412, x = 0.5, y = 0.5, roles = { "gossip" } }
    local g2 = mock.new({ savedVariables = game:logout() })
    local ns2 = g2:loadAddon()
    g2:login()
    T.ok(ns2.db.global.pois["npc-6401-innkeeper"])
  end)
end)

T.describe("flight points from the client", function()
  T.it("loads every flight point on the zone map at login, with faction, no discovery needed", function()
    local game = mock.new()
    game.taxi = { [1412] = {
      { nodeID = 22, name = "Thunder Bluff, Mulgore", position = { x = 0.47, y = 0.50 }, faction = 1 },
      { nodeID = 99, name = "Somewhere Alliance", position = { x = 0.10, y = 0.10 }, faction = 2 },
    } }
    local ns = game:loadAddon()
    game:login()
    local p = ns.db.global.pois["taxi-22"]
    T.eq(p.kind, "flight_master")
    T.eq(p.faction, "Horde")
    T.eq(p.source, "client")
    game:slash("near flight")
    T.eq(ns.Waypoints.current.title, "Thunder Bluff, Mulgore", "the Alliance one is skipped")
    T.eq(#ns.MapPins:PinsFor(1412), 1)
  end)
  T.it("a saved class record its title contradicts is ignored (bug 2026-12-02)", function()
    local _, ns = session()
    local N = ns.Nearest
    T.eq(N.TitleProfession("junior herbalism trainer"), "herbalism")
    T.eq(N.TitleProfession("first aid trainer"), "first aid")
    T.eq(N.TitleProfession("druid trainer"), nil)
    ns.db.global.teaches = { [267335] = "druid", [3602] = "druid" }
    local herb = { kind = "trainer", npcID = 267335, title = "Junior Herbalism Trainer" }
    T.ok(N.Fits(herb, "trainer:herbalism", { want = "trainer", what = "herbalism", level = 20 }), "found as a herbalist again")
    T.no(N.Fits(herb, "class_trainer", { want = "trainer", cls = "druid", level = 20 }), "and no longer as a druid trainer")
    T.ok(N.Fits({ kind = "trainer", npcID = 3602, title = "Druid Trainer" }, "class_trainer", { want = "trainer", cls = "druid", level = 20 }),
      "a record its title agrees with still counts")
    T.no(N.RecordContradicted("herbalism", "Herbalist"), "a profession record is never second-guessed")
  end)
end)
