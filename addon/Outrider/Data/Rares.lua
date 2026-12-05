-- Data/Rares.lua  (P2-02 rare data pack seed)
-- Rares Gary hunts first. Hard rule 7: nothing invented.
--   * Captured: entries Outrider's discovery recorded on Gary's client
--     (npcID, map, level, family, one position), read from SavedVariables
--     2026-11-15 with tools/discovered-to-pack.lua. Seen in game on Forever,
--     so verified = true only where Gary also confirmed it (Mystmane: tamed
--     2026-11-11); the others stay false until he says he saw them.
--   * Cited: npcIDs from Warcraft DB (Classic) page titles, read 2026-11-15
--     (tbc.warcraftdb.com/wowclassicdb/tbc/npc/<id>). Mulgore was redrawn on
--     Forever (C14), so no coordinates and no family until captured.
-- mapID 2521 is the zone where Gary's Skyborne characters start (captured).

local _, ns = ...
local DISC = "discovery on Gary's client 2026-11-15"
local WDB = "Warcraft DB (Classic) npc page, read 2026-11-15; Forever not checked"

ns.Data:Register("rare", "seed", {
  { npcID = 259388, name = "Mystmane", mapID = 2521, verified = true, confidence = "verified",
    level = { 13, 13 }, beast = { family = "Bear", tameable = true, attackSpeed = 2 },
    spawns = { { x = 0.598, y = 0.344 } }, shares = { 250936 },
    verifiedOn = { date = "2026-11-11", note = "Gary tamed it with the tame macro" },
    source = DISC },
  { npcID = 250936, name = "Den'dralass", mapID = 2521, verified = false,
    level = { 12, 12 }, beast = {},
    spawns = { { x = 0.599, y = 0.344 } }, shares = { 259388 },
    notes = "Seen at Mystmane's spot", source = DISC },
  -- captured 2026-11-20 from Jekar's save (targeted alive, later seen dead, both at 63.3, 62.3)
  { npcID = 259398, name = "Galemender Delanea", mapID = 2521, verified = false,
    level = { 11, 11 }, spawns = { { x = 0.633, y = 0.623 } },
    notes = "By the lake east of Shrine of Akir", source = "discovery on Gary's client 2026-11-20" },
  -- Gary, 2026-12-04: "an exact spawn point for Tel'Daeor". QuestieDB 1.1.7
  -- (Questie v12.16.0, NPC 259385) lists 19 spots on 2521: 16 in one patch
  -- east of the Shrine of Akir (64.4-66.9, 50.8-55.8: where it walks), one
  -- pair at 59.1, 50.7 and one at 60.1, 34.2, Mystmane's spot (Gary's notes:
  -- a shared spawn pool with Mystmane and Galemender Delanea). First pin =
  -- the centre of the patch. Not seen on Forever yet.
  { npcID = 259385, name = "Tel'daeor the Stormspeaker", mapID = 2521, verified = false,
    spawns = { { x = 0.656, y = 0.532 }, { x = 0.591, y = 0.507 }, { x = 0.601, y = 0.342 } },
    shares = { 259388, 259398 },
    notes = "Walks 64-67, 51-56 east of the Shrine of Akir; also 59.1, 50.7 and Mystmane's spot (shared spawn pool)",
    source = "QuestieDB 1.1.7 (Questie v12.16.0) NPC 259385, read 2026-12-04; Forever not checked" },
  { npcID = 259394, name = "Snapbeak the Quick", mapID = 2521, verified = false,
    level = { 9, 9 }, elite = true,
    spawns = { { x = 0.351, y = 0.582 } }, source = DISC },
  -- Forever spawns from conquestcapped.com/guides/wow-forever/wow-forever-the-rake/
  -- (read 2026-11-15; a Forever guide, so the redrawn map): main 51.5, 27.5
  -- west of Red Rocks, north about 49, 16; it wanders a little around each.
  -- Torrant has one (stable slot 2, creatureID 5807, Cat, read 2026-11-15
  -- 19:16); as his pet at level 12 it attacks every 1.17 s (PetStatus).
  -- The spawn points are still the guide's, not captured.
  { npcID = 5807, name = "The Rake", mapID = 1412, verified = true, confidence = "verified",
    level = { 10, 10 }, beast = { family = "Cat", tameable = true, attackSpeed = 1.17, abilities = { "Faster Attack" } },
    verifiedOn = { date = "2026-11-15", note = "Torrant's tamed pet: stable creatureID 5807, pet speed 1.17 s" },
    spawns = { { x = 0.515, y = 0.275 }, { x = 0.49, y = 0.16 } },
    notes = "Wanders around each spot: circle the hills west of Red Rocks. Khreos tamed it at 52.0, 27.4 (2026-11-15, layer 23)",
    source = "conquestcapped.com Forever guide (spawns, family, speed), read 2026-11-15; npcID: " .. WDB },
  -- Forever-only (added in 1.60.1): npcID and spot from warcraft.wiki.gg/wiki/Coldrasp,
  -- spawns, speed and abilities from conquestcapped.com/guides/wow-forever/wow-forever-coldrasp/
  -- (read 2026-11-15). Gary saw one as another hunter's pet: level 12, 1.1 s.
  { npcID = 274300, name = "Coldrasp", mapID = 1420, verified = false, confidence = "community",
    level = { 12, 12 }, beast = { family = "Wolf", tameable = true, attackSpeed = 1.5, abilities = { "Furious Howl", "Faster Attack III" } },
    spawns = { { x = 0.197, y = 0.656 }, { x = 0.195, y = 0.704 } },
    notes = "Spirit wolf skin; wanders the mushroom ring west of Deathknell; respawn hours, not minutes",
    source = "warcraft.wiki.gg (Forever) and conquestcapped.com Forever guide, read 2026-11-15" },
  -- Forever-only cat: npcID (its Wowhead link), spawns, speed and look from
  -- conquestcapped.com/guides/wow-forever/wow-forever-ghostfang/ (read 2026-11-15).
  -- It waits at one of four points in the eastern hills, no patrol.
  -- Gary tamed it on Khreos 2026-11-15: the stable list reads creatureID
  -- 276111, Cat, level 10. Right after the tame the pet read 1.71 s and
  -- 12.3-15.8 damage (unhappy); fed, at 19:42 it read 1.96 s and 16.4-21.1
  -- (x1.333, the unhappy -25% gone). 1.96 is the settled speed.
  { npcID = 276111, name = "Ghostfang", mapID = 1426, verified = true, confidence = "verified",
    level = { 10, 10 }, beast = { family = "Cat", tameable = true, attackSpeed = 1.96 },
    verifiedOn = { date = "2026-11-15", note = "Gary tamed it on Khreos; stable creatureID 276111, pet speed 1.96 s once settled" },
    spawns = { { x = 0.745, y = 0.632 }, { x = 0.795, y = 0.430 }, { x = 0.808, y = 0.463 }, { x = 0.817, y = 0.555 } },
    notes = "White coat, blue-violet back (unique skin); no fast-attack ability; respawn about 30 min (beta)",
    source = "conquestcapped.com Forever guide, read 2026-11-15" },
  { npcID = 3056, name = "Ghost Howl", mapID = 1412, verified = false, confidence = "community",
    spawns = {}, notes = "Mulgore was redrawn: no spawn points until Outrider captures it", source = WDB },
})

-- Spots Gary reported a rare at before Outrider saw it (2026-11-20: he circled
-- them on a map screenshot). Read from the screenshot: about 1-2% off. Shown
-- as a rare pin until a known rare is seen within ~4% of the spot.
ns.Data:Register("poi", "reported rares", {
  { id = "2521-akir-camp", kind = "rare_spot", mapID = 2521, x = 0.604, y = 0.519, verified = false, confidence = "unknown",
    name = "A rare spawns near here (not seen by Outrider yet)",
    note = "Gary's report: by the camp west of Shrine of Akir. Mouse over it when it's up and Outrider records it.",
    source = "Gary 2026-11-20, circled on a map screenshot" },
})
