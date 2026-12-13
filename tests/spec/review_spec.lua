-- Character review (Gary, 2026-12-13). Records and game data here are test data
-- shaped like Jekkar's first record (level 12 rogue).
local T, mock = ...

local function start(opts)
  local game = mock.new(opts or { class = "ROGUE", level = 12, race = "Orc" })
  local ns = game:loadAddon()
  game:login()
  return game, ns, ns.Review
end

local ROGUE_W = { ITEM_MOD_AGILITY_SHORT = 1.0, ITEM_MOD_STRENGTH_SHORT = 0.5, ITEM_MOD_STAMINA_SHORT = 0.5 }

local function rogueRecord()
  return {
    at = 1000,
    who = { level = 12, class = "ROGUE" },
    gear = {
      [5] = { name = "Duskstalker's Hide", ilvl = 11, quality = 2, type = "Leather", dura = 55, duraMax = 55 },
      [6] = { name = "Worn Leather Belt", ilvl = 7, quality = 0, type = "Leather", dura = 18, duraMax = 18 },
      [7] = { name = "Handstitched Leather Pants", ilvl = 10, quality = 2, type = "Leather" },
      [8] = { name = "Azure Gustwoven Boots", ilvl = 11, quality = 2, type = "Leather" },
      [9] = { name = "Vuldren Hide Bracers", ilvl = 5, quality = 1, type = "Leather" },
      [10] = { name = "Azure Gustwoven Gloves", ilvl = 11, quality = 2, type = "Leather" },
      [11] = { name = "Ancient Heirloom", ilvl = 1, quality = 1, type = "Miscellaneous" },
      [15] = { name = "Hunter's Simple Cloak", ilvl = 8, quality = 2, type = "Cloth" },
      [16] = { name = "Enamelled Broadsword", ilvl = 14, quality = 2, type = "One-Handed Swords",
        stats = { ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 7.3 } },
      [17] = { name = "Carving Knife of Spirit", ilvl = 11, quality = 2, type = "Daggers",
        stats = { ITEM_MOD_SPIRIT_SHORT = 2, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 5.1 } },
      [18] = { name = "Bristlebark Bow", ilvl = 12, quality = 2, type = "Bows" },
    },
    bags = { { name = "Tough Hunk of Bread", count = 5, quality = 1 }, { name = "Broken Fang", count = 3, quality = 0, sell = 12 } },
    bagSpace = { { bag = 0, size = 16, free = 1 }, { bag = 1, size = 6, free = 1, name = "Small Pouch" } },
    professions = { { name = "Mining", skill = 76, max = 150 }, { name = "Engineering", skill = 51, max = 75 },
      { name = "First Aid", skill = 51, max = 75 }, { name = "Cooking", skill = 36, max = 75 } },
    quests = { { id = 1, title = "The Fargodeep Mine", level = 7, complete = true }, { id = 2, title = "Old Errand", level = 3 } },
    actions = { { kind = "spell", name = "Sinister Strike" }, { kind = "spell", name = "Eviscerate" }, { kind = "macro", name = "Strike" } },
    macros = { { name = "Strike", body = "/castsequence [stealth,harm,nomod] reset=target Pick Pocket,Sinister Strike\n/cast [combat,nomod] Kick" } },
  }
end

local function rogueCtx()
  return {
    class = "ROGUE", className = "Rogue", level = 12, weights = ROGUE_W, armorType = 2,
    known = { backstab = true, ["pick pocket"] = true, ["slice and dice"] = true, gouge = true, sprint = true },
    classSpells = { "Backstab", "Eviscerate", "Gouge", "Pick Pocket", "Sinister Strike", "Slice and Dice", "Sprint" },
    trainNow = { { name = "Kick", level = 12, cost = 1800 } }, trainSource = "trainer",
    trainSoon = { { name = "Expose Armor", level = 14 }, { name = "Garrote", level = 14 } }, trainNext = 14,
    talentPoints = 0,
  }
end

local function find(list, key)
  for _, f in ipairs(list) do if f.key == key then return f end end
end

T.describe("character review", function()
  T.it("rates gear slot by slot: grey, old, wrong stats, empty slots", function()
    local _, _, R = start()
    local by = R.Findings(rogueRecord(), rogueCtx())
    T.eq(find(by.gear, "gear:grey:6").prio, R.URGENT, "a grey belt")
    T.eq(find(by.gear, "gear:old:11").prio, R.HIGH, "item level 1 at level 12")
    T.eq(find(by.gear, "gear:old:9").prio, R.MEDIUM, "item level 5 at level 12")
    T.contains(find(by.gear, "gear:stats:17").text, "Spirit")
    T.eq(find(by.gear, "gear:empty:1").prio, R.HIGH, "no helm")
    T.eq(find(by.gear, "gear:empty:2").prio, R.MEDIUM, "no necklace")
    T.eq(find(by.gear, "gear:empty:13").prio, R.LOW, "trinkets wait")
    T.no(find(by.gear, "gear:empty:17"), "off hand is filled")
    T.no(find(by.gear, "gear:armor:15"), "a cloth cloak is normal")
  end)

  T.it("sees the dagger in the off hand and the stronger weapon in the main hand", function()
    local _, _, R = start()
    local by = R.Findings(rogueRecord(), rogueCtx())
    T.contains(find(by.weapons, "weapons:rogue:dagger").text, "off hand")
    T.no(find(by.weapons, "weapons:swap:hands"), "the sword is the stronger weapon")
  end)

  T.it("training, spells missing from bars (macros count), professions, quests and bags", function()
    local _, _, R = start()
    local by = R.Findings(rogueRecord(), rogueCtx())
    T.contains(find(by.training, "training:train").text, "Kick")
    T.contains(find(by.training, "training:train:next").text, "Garrote")
    local bars = find(by.bars, "bars:bars").text
    T.contains(bars, "Slice and Dice")
    T.contains(bars, "Gouge")
    T.no(bars:find("Pick Pocket", 1, true), "Pick Pocket is in the Strike macro")
    T.no(bars:find("Eviscerate", 1, true), "on a bar")
    T.contains(find(by.professions, "professions:rank:Engineering").text, "Journeyman")
    T.contains(find(by.professions, "professions:rank:First Aid").text, "Journeyman")
    T.no(find(by.professions, "professions:rank:Mining"), "Mining 76/150 needs nothing yet")
    T.no(find(by.professions, "professions:rank:Cooking"), "Cooking 36/75 isn't ready")
    T.contains(find(by.quests, "quests:ready").text, "Fargodeep")
    T.contains(find(by.quests, "quests:grey").text, "Old Errand")
    T.eq(find(by.bags, "bags:full").prio, R.HIGH, "2 free slots")
    T.contains(find(by.bags, "bags:missing").text, "3 empty bag slots")
    T.contains(find(by.bags, "bags:greys").text, "1 grey item")
  end)

  T.it("a hunter short on ammo is told about the ammo in the bank", function()
    local _, _, R = start()
    local d = { gear = { [16] = { name = "Axe", ilvl = 30, quality = 2 }, [18] = { name = "Crossbow", ilvl = 32, quality = 3 } },
      bags = { { name = "Solid Shot", count = 150, type = "Projectile" } } }
    local by = R.Findings(d, { class = "HUNTER", level = 33, bankAmmo = 2215 })
    local f = find(by.weapons, "weapons:hunter:ammo")
    T.eq(f.prio, R.HIGH)
    T.contains(f.text, "2215 in your bank")
  end)

  T.it("next steps tick themselves off when the record no longer shows them", function()
    local _, _, R = start()
    local _, all = R.Findings(rogueRecord(), rogueCtx())
    local steps = R.Steps(all, { { key = "q1", text = "Hand in a quest" } })
    T.ok(#steps > 3)
    T.eq(steps[1].prio, R.URGENT, "most urgent first")
    local store = R.Track({}, steps, 100)
    -- the grey belt is replaced
    local d = rogueRecord()
    d.gear[6] = { name = "Agile Belt", ilvl = 12, quality = 2, type = "Leather" }
    local _, all2 = R.Findings(d, rogueCtx())
    R.Track(store, R.Steps(all2, {}), 200)
    T.eq(store.done[1].key, "gear:grey:6")
    T.eq(store.done[1].at, 200)
    for _, s in ipairs(store.done) do T.no(s.key:find("^whatnow:"), "What now's picks come and go without ticking") end
  end)

  T.it("runs live on the saved record and the page builds without errors", function()
    local game, ns, R = start()
    ns.db.char.dossier = rogueRecord()
    local r = R:Run()
    T.ok(r and #r.all > 0, "findings from the saved record")
    T.ok(ns.db.char.review.open, "steps saved")
    local f = ns.db.char.review.findings
    T.ok(f and #f.list == #r.all, "findings saved as plain lines for the desktop snapshot")
    T.ok(f.list[1].text and f.list[1].prio and f.list[1].area, "each line has priority, area and text")
    game:slash("review")
    T.eq(#ns.Errors.list, 0)
    -- a new record refreshes the saved review by itself
    ns.db.char.review.findings = nil
    ns.Dossier:Capture("test")
    T.ok(ns.db.char.review.findings, "review saved after the record")
  end)
end)
