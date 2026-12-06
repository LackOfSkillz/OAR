# Decisions

## Made (with reasons)

| # | Decision | Why | Date |
|---|---|---|---|
| D1 | One addon with switchable modules, not a bundle of separate addons | One settings model, one UI, no addon conflicts; modules still off by default where another addon does it better | 2026-11 |
| D2 | Hook Questie, TomTom, Auctionator/TSM, GearQuest instead of copying them | They hold large maintained datasets; copying means maintaining it forever | 2026-11 |
| D3 | Skin Blizzard frames (Phase 7) instead of replacing them; step aside for ElvUI/EllesmereUI | Replacing unit frames and bars is where taint and breakage live | 2026-11 |
| D4 | Account-wide SavedVariables with per-character sections | Cross-character copy, inventory totals, single file for the companion app | 2026-11 |
| D5 | Self-building data (discovery mode) plus small verified packs | Forever redrew zones; old Classic coordinates can't be trusted | 2026-11 |
| D6 | No automation; advice never acts | Blizzard ToS; Gary's account | 2026-11 |
| D7 | AI advisor parked until Phase 9; snapshot and advice loader shipped dormant | Don't hold up the core; make the later step cheap | 2026-11 |
| D8 | Name: **Outrider** (was the working name OAR). Globals and frames `Outrider_*`, internal messages `OTR_*`, export strings `OTR1:`, slash `/outrider` and `/ride` | A scout who rides ahead, spots what is coming, maps the land and reports back; fits every class; no CurseForge collision found on 2026-11-11 (Lodestar, Wayfarer, Vigil, Kindred, Hearthside were taken) | 2026-11-11 |
| D9 | Place data: flight points come from the client (`C_TaxiMap`, every node on the zone map, verified); Questie's NPC database is read at runtime if Gary installs Questie (hook, never copied, zones Forever left unchanged only); discovery covers Forever's new and redrawn zones and confirms the rest. No bulk import from Wowhead or fan sites | Classic databases lack Forever's new zones (map 2521) and redrawn Mulgore; copying third-party data raises licence questions; the client's own data is exact | 2026-11-11 |
| D10 | **Historical decision superseded 2026-11-18 by D20:** Questie data: Gary chose a **private copy** (2026-11-11). A tool extracts service NPCs from QuestieDB into a separate, git-ignored data addon that stays on Gary's PC and out of any public release; Outrider loads it only if present and never needs Questie. Questie and QuestieDB v12.6.5 (official GitHub release, Forever interface 16001) were installed into AddOns with Gary's explicit OK, a one-off exception to hard rule 2 | Gary wants Questie's data without depending on Questie; its licence only allows copying under GPLv3 and is unclear for old contributors, so the copy stays private until the licence question (Q2) is settled | 2026-11-11 |
| D11 | Our own data addons `InterfaceAddOnsOutrider_Data_*` may be written by their generator tools (e.g. `py tools/import_questie.py --deploy`), in addition to `Outrider` via deploy.ps1. Installing anyone else's addon still needs Gary's OK each time | The private NPC pack (D10) is a separate load-on-demand addon so Outrider never depends on it | 2026-11-11 |
| D12 | Chat spell check uses the SCOWL / English Speller Database size-60 list, US + GB spellings, downloaded once from app.aspell.net with Gary's OK and built by `tools/build_words.py` into the load-on-demand addon `Outrider_Data_Words` (kept in the repo with its LICENSE.txt; deploy.ps1 copies `addon/Outrider_Data_*`) | Gary chose "Full list" and "Both" spellings; the licence allows redistribution with the copyright notice | 2026-11-11 |
| D13 | Gear sources (P6-05) come from the same private QuestieDB copy (D10) through `tools/import_gear.py`, into the load-on-demand addon `Outrider_Data_Gear` (git-ignored, deployed with `--deploy`, never released). Only sources are copied (quest, vendor, named drop with positions); stats are read in game. Dungeon drops are missing until Questie dungeon areas map to client maps | Spec asked for a gear pack from cited sources; Questie is the cited source Gary already approved | 2026-11-11 |
| D14 | Creatures and rares for the Finder come from the same private QuestieDB copy (D10) through `tools/import_mobs.py`, into the load-on-demand addon `Outrider_Data_Mobs` (git-ignored, deployed with `--deploy` per D11, never released): hostile NPCs with level range, rank and up to 4 spread spawn points per map | Gary asked for a finder over "available data, not only places I know" (2026-11-13) | 2026-11-13 |
| D15 | Herb and ore spawns come from the same private QuestieDB copy (D10): its Forever objects carry every herb and ore node with spawn points in Forever's own areas (Zephras Isle included). `tools/import_nodes.py` writes the load-on-demand addon `Outrider_Data_Nodes` (git-ignored, deployed with `--deploy` per D11, never released). GatherMate2's Classic dump was not used: no licence, 2019 coordinates, and Questie already had Forever data | Gary asked to pull the node map into Outrider (2026-11-13) | 2026-11-13 |
| D14 | Visual direction: **Clean dark** (flat dark panels, 1px borders, blue accent; the existing Theme.lua tokens) | Gary picked it from the three-way mockup (Clean dark / Classic+ / Minimal), 2026-11-11 | 2026-11-11 |
| D15 | Fonts: keep the game font (Fonts\FRIZQT__.TTF); no bundled font, so no font licence to carry. Textures stay WHITE8x8 (own flat bars and 1px borders), registered with LibSharedMedia when it is loaded | Gary chose "Keep the game font" over Inter / Roboto Condensed, 2026-11-11 | 2026-11-11 |
| D16 | Companion app (P9-03) in Python, standard library only (Gary chose Python). It reads Outrider.lua as plain data (never executed) and may write exactly one file, `Interface\AddOns\Outrider\Advisor\Advice.lua`, as the P9 design says; that is the one planned exception to "only deploy.ps1 writes there". Off until companion/config.json says enabled; no network | Gary picked Python, 2026-11-11 | 2026-11-11 |
| D17 | Advisor model: Claude in the Claude Code app (Gary chose it over a local model). The companion is a project MCP server (`.mcp.json`, `py -I companion/run.py`); `/advise` (.claude/commands/advise.md) tells Claude how to read the snapshot and write advice. No API key, no extra install; companion/config.json enabled on this PC. Watch mode (ask automatically on every snapshot) is not used: Gary asks with /advise | 2026-11-11 | 2026-11-11 |
| D18 | **Advice only.** Outrider and its companion advise and inform; they never automate. No screen or window capture, no memory reading, no input, no in-game bridge (the AI-05 transport experiments are rejected, not postponed). Advice reaches the game as a pasted code (no reload) or the data-only Advice.lua that `write_advice` writes (D16; seen after a /reload). WoW lets an addon receive nothing from outside while it runs, so copy and paste is the closest to real time that is safe | Gary, 2026-11-15: "AI for game intelligence, not game bot or game automation"; writing advice kept ("doesn't automate any game process") | 2026-11-15 |
| D19 | **Development screenshots of Outrider's own UI are allowed.** `/ride tour` opens each Outrider page and, on each click of Next by Gary, saves one screenshot with the game's own Screenshot(), so Claude can review the interface. Development only: it pictures Outrider's pages, never gameplay; nothing is captured without Gary's click, never in combat, nothing leaves the PC. D18 still holds for normal play (no screen or window capture, no input, no bridge) | Gary, 2026-11-18: "we're not screenshotting gameplay, we're screenshotting the user interface that we're building to improve it" | 2026-11-18 |

| D20 | **Project license and publication (2026-11-18): Gary Mix chose GNU GPLv3-only for original Outrider software and elected to make the data and quest packs public.** Root `LICENSE` is an unmodified copy of GPLv3 and `COPYRIGHT.md` credits Gary Mix as Outrider's creator. QuestieDB-originated content retains upstream copyrights and its acknowledged historical-contributor rights uncertainty. Generated Questie-derived packs are not currently checked into this repository (local `private/` is git-ignored), so a separate verified data-publication action is still outstanding. | Gary Mix's express release and credit direction, superseding the privacy decision D10 for intended distribution, but not removing upstream rights conditions or granting ownership of third-party data | 2026-11-18 |

| D21 | **Public data-pack publication approved 2026-11-18:** Gary Mix explicitly instructed Outrider to commit all generated data and quest packs to a public repository. Public target is `LackOfSkillz/outrider-releases` (while source `LackOfSkillz/OAR` remains private). Full GPLv3 and Outrider attribution are now committed publicly, along with the complete `Outrider_Data_Words` addon under its own ESDB license. Six QuestieDB-derived generated packs (NPC, Gear, Mobs, Nodes, Dungeons, Quests) are **still unavailable as standalone source in public GitHub**; they remain local outputs in the git-ignored `private/` directory and require an export from Gary's Windows checkout. Publication script `tools/publish_public_packs.py` validates all six, excludes SavedVariables and personal shared observations, and stages public source with per-pack GPL and attribution. The private Outrider repo has not been made public. | This is the owner's explicit distribution instruction, superseding historical private-only decisions D10/D13-D15. Publication is partial until the actual generated files are exported; do not claim otherwise. QuestieDB's historical contributor rights caveat remains. | 2026-11-18 |

| D22 | **Intelligence 2.0 design (2026-11-18):** Gary Mix directed a new universal, class- and role-aware AI coaching edition, with deterministic Opportunity Radar, economy and vendor-arbitrage advice, and optional grounded local/cloud models. The minimum release bar covers all nine original classes and their documented roles, not Hunter alone. Reuse existing Outrider AI modules. Preserve the 2026-11-15 D18 advice-only policy: no automated game controls and no external live-game capture/bridge without a separate explicit decision and policy review. The [engineering blueprint](intelligence/OUTRIDER_INTELLIGENCE_2_0_UNIVERSAL_ENGINEERING_BLUEPRINT.md) and [implementation backlog](intelligence/OUTRIDER_INTELLIGENCE_2_0_IMPLEMENTATION_BACKLOG.md) define scope; they do **not** claim implementation or Blizzard endorsement. | Product direction based on Gary's specific request for a full-class AI experience | 2026-11-18 |

| D23 | **CurseForge distribution (2026-11-21):** Gary chose to publish Outrider on CurseForge. The release zip is built by `tools/curseforge.ps1` (Outrider, Outrider_Data_Words and the six QuestieDB-derived data addons with their GPLv3 notices; no installer, updater, shared world knowledge or any program file) and uploaded through CurseForge's upload API (`CF_API_KEY` token kept in Gary's user environment, project ID as `## X-Curse-Project-ID` in the TOC). Project creation, logo, description, categories and licence are set once on the website (the API has no endpoint for them). The one-click installer and updater stay on GitHub releases. The six data pack sources were published to `outrider-releases/data-packs` the same day, completing D21. Steps and listing text: [CURSEFORGE.md](CURSEFORGE.md) | CurseForge app and WowUp are how most players install addons; the source repo is private, so the BigWigs or CurseForge git packagers don't apply | 2026-11-21 |

| D24 | **Gary's walked paths ship with Outrider (2026-11-21):** the breadcrumbs of all Gary's characters go into `addon/Outrider_Data_Trails` (positions only: no times, no names, rounded to 0.1% of the map), made by `tools/export_trails.ps1` from a copy of his SavedVariables, and ship in every package. The way-there dots use them as walked ground; they never show as anyone's own trail. Original Outrider data, GPL-3.0-only | Gary: "Yes, ship them" (so players get roads and cave entrances in zones they never walked; Dun Morogh and Zephras Isle have no patrol data) | 2026-11-21 |

| D25 | **Outrider network test over a hidden channel (2026-11-22):** to find out whether Outrider users can reach each other realm-wide without a group or guild, the NetTest module (off by default, a switch on the Sharing page) joins the hidden channel `OutriderNet`, removes it from every chat window, and sends `hi|build|random tag|count` once a minute as an addon message on CHANNEL; it logs the join, each send's result, its own echo and hellos from other users. A test only: hard rule 10 still limits real sharing to guild, party, raid and whisper until the result is in. If channels are blocked on Forever (C11), the fallback is a whisper web between Outrider users who have met | Gary: "let's test it, write the code" | 2026-11-22 |
| D26 | **Memory budget 80 MB, judged after cleanup (2026-11-25):** the 3 MB budget dated from 45 modules (2026-11-11). With 135 modules and the player's own saved data (about 13 MB), Outrider measured 36 MB after login and settled at about 65 MB as caches filled (27- and 9-minute sessions both ended at 65 MB after a garbage collection). The budget is checked on the figure after a collection (the logout report collects first); the live figure on the Performance page counts short-lived memory not cleaned up yet and is shown, not judged. Passing 80 MB means a cache without a limit. Short-lived memory made per part is tracked separately and is the thing to keep cutting (it causes collection stutters) | Gary: "if we cant reduce memory we need to set a new baseline" | 2026-11-25 |
| D27 | **Vanguard privacy line drawn at collection (approved by Gary 2026-11-26, VG00-03):** other players' inspected gear, talents, names and GUIDs stay in memory only (current view, dropped on group leave or logout) and are never written to saved data, logs or exports; what is saved is your own data or anonymous run-level aggregates, and those follow the preservation override (archived, never deleted). Capability probes keep shapes and counts only. Full matrix: docs/vanguard/VG00-03_POLICY_PRIVACY_ADR.md. Scope: Vanguard and inspection data; the older Census sightings (name, class, level, zone, time) are a separate, existing feature. Review corrections R01/R02 done 2026-11-26. Decided with it (Gary, 2026-11-26): inspect cache 5 minutes, cleared on group leave, logout or reload, expired data shown as stale; hover inspect stays on by default with a setting to turn it off, and every inspect goes through one shared InspectBroker; named run history with friends is deferred until a separate consent design is approved | Vanguard spec section 4 + owner data-preservation override; ChatGPT VG00 review: conditional accept; Gary approved 2026-11-26 | 2026-11-26 |
| D28 | **Vanguard gates batched into one final review (Gary, 2026-11-26):** Gary is away from the game and asked to keep going through all Vanguard phases without stopping at each VGxx-GATE; ChatGPT reviews everything once, when all phases are done. Each phase still gets its own evidence file, full test run, deploy and pushed commit, and every live check stays marked pending (never passed without Gary in game). Not covered: merge to main, release or CurseForge upload, and VG07 (Command Center), which still need their own approval | Gary's message 2026-11-26 ("loop through all the phases until complete"; earlier: "we will let gpt review when all phases are complete") | 2026-11-26 |
| D29 | **VG07 desktop extensions authorized (Gary, 2026-11-26):** Gary answered "Yes proceed" to starting VG07. The Command Center itself (OCC) is not built, so VG07 is built in the existing companion as `companion/outrider_companion/vanguard/`, with its own small SQLite vault in the OCC style (`%LOCALAPPDATA%\Outrider\CommandCenter\vanguard.sqlite`) that OCC can adopt later. Local only, no network, nothing written inside the game folder, the addon stays independent. The forecast pipeline still fits nothing until the pre-registered plan is approved in `companion/policy.json`, and no card is ever approved by code. Not covered: merge, release, upload | Gary's message 2026-11-26 ("Yes proceed") | 2026-11-26 |
| D30 | **Questie quest sharing, both ways (Gary, 2026-12-05: "Yes, build it"):** Outrider reads and writes Questie's party messages (prefix `questie`, Questie 12.6.5's serializer, byte stream and AceComm pieces, ported under GPLv3 in `Modules/QuestieWire.lua`, checked byte for byte against Questie's own code). It reads party, raid and whisper messages only, never YELL or Questie's public channel. It sends only once a Questie user in the group has been heard, so a group without one gets nothing (hard rule 10). It gives the Questie version as `0.0.0`, so Questie never tells its user to update. It sends nothing when Questie runs on the same PC. Sending is on by default and `/ride share questie off` stops it; reading is always on. Objective IDs come from the unverified quest pack; an unknown one goes as 0 | Gary's choice "Yes, build it" (two-way) over read-only | 2026-12-05 |

## Open questions for Gary

| # | Question | Options | Recommendation | Needed by |
|---|---|---|---|---|
| Q2 | Personal use or public release | personal / friends via zip / public on CurseForge and Wago | Personal first, decide at the end of P3 | P3 gate |
| Q3 | License | **Decided 2026-11-18** | Gary Mix selected GPL-3.0-only for original Outrider software. Root `LICENSE`, `COPYRIGHT.md`; public QuestieDB-derived packs approved in principle, contingent on including correct attribution, corresponding source, and review of historical rights caveat. | No longer open for original Outrider work; publication compliance ongoing. |
| Q5 | Guild sharing on by default for guildmates who install it | yes / opt-in | Opt-in per character | P8 |

- 2026-11-11: Questie and QuestieDB were removed from AddOns at Gary's request. The importers read the saved zip in private/questie-source; Outrider runs without Questie (D10 holds).

- 2026-11-11: P6-07 GearQuest bridge skipped: GearQuest Forever is not installed on Gary's PC. If he installs it, check for a public API and add a read-only bridge.
- 2026-11-11: GearQuest Forever v1.1.3 installed at Gary's request (zip kept in private/gearquest-source). Its licence is All Rights Reserved, so Outrider only reads its global table in game (GearQuestBridge) and never copies its data. Outrider's nearby-upgrade toast yields to GearQuest's own toasts.

- 2026-11-12 (Claude): thrown weapons are never a hunter upgrade (Auto Shot and hunter shots need a bow, gun or crossbow). Rule from Classic; check on Forever if Gary ever wants thrown for a hunter.
- 2026-11-12 (Claude): hunter Fight macro is a priority list, not logic. A macro can't read cooldowns or debuffs, so line order decides: melee strikes before shots (range makes one set fail), once-per-target spells as `/castsequence reset=target X,null`, Serpent Sting `reset=15/target`. Created only from Gary's click, then kept current automatically (it is our own macro). Unverified on Forever: that a failed line falls through to the next, and the reset=15 timing; the per-fight cast log checks both. Blizzard's own one-button rotation (C_AssistedCombat) is in the probe; if Forever has it, it's an alternative.
- 2026-11-12 (Claude, Gary had no preference): hunter macros split into Fight (ranged) and Strike (melee), two keys, because Forever allows one spell attempt per press and a macro can't see range (C16b). Supersedes the one-key design above.

## One-press profession macros (2026-11-12, Claude, Gary asked)
- "Cook", "Brew", "Herb" macros run `/ride make <Profession>`. One press = one `C_TradeSkillUI.CraftRecipe(id, all you can make)`, the same as Blizzard's Create All button, only from Gary's press (hard rule 1).
- Picks the learned recipe you have every reagent for, best skill-up colour first (orange, yellow, green, grey last). Grey is still made when nothing better is possible, because Gary asked for "whatever you have ingredients for".
- The window opens on the first press if it is closed (`OpenTradeSkill` with the skill line from `GetProfessions`, no typed-in IDs); crafting needs the window loaded, so that press may only open it.
- Herbalism in Classic is gathering only; its macro says "no recipes" unless Forever gives it recipes. Unverified on Forever.
- Cooking is not in GetProfessions on Forever (measured 2026-11-12: /ride make made Brew and Herb only); Crafter also counts professions whose window was opened. Herbalism's window lists 196 gathering entries, nothing craftable.

## Herbalism helper (2026-11-12, Gary asked to borrow from herbalism addons)
- Looked at GatherMate2 (node map + Wowhead data import) and the skill-tooltip addons (Can I Gather It?, GatherSkillTooltip, NodeInfo). Borrowed ideas only: no code (licences not checked) and no imported node data (Classic coordinates are wrong on Forever, hard rule 7).
- Built: Find Herbs off reminder (once per session), pin a node on mouseover (not only after gathering), object tooltip lines logged to learn Forever's wording.
- Not yet: required-skill line on herb tooltips. Needs a cited skill table (Icy Veins blocked the fetch) or Forever's own tooltip text; the logged tooltips decide which.

## Journey: best gear and XP quests anywhere, with a route (2026-11-13, Gary)
- Gary's choices: travel data from guides + learning; XP ranked by XP per minute; a new Journey hub tab.
- Travel graph: walk on one continent (7 yd/s), fly between flight points this character knows (30 yd/s + 20 s), rides from Data/Transports.lua (guides, zones by name, docks only where cited) plus rides learned from loading screens that were not a flight, teleport, hearthstone or death. All times are estimates for ranking.
- The guide re-plans from where Gary stands after each leg (arrival, landing, loading screen, new zone), so it never needs a step counter and fixes itself after a detour. Flights and rides are Gary's to take; the guide names them once in chat.
- Quest XP is not in the pack: estimated from quest level (1.5 q^2 + 55 q + 120), cut for quests 6+ levels below like Classic. Red and grey quests are left out.
- Zephras Isle (Alliance): the only listed exit is the Valanaar skycutter, first ridden in The Magical City of Dalaran. Until a ride off the isle is known, off-island targets show "no known way yet".

## Finder (2026-11-13, Gary: "feature-rich map, searchable and sortable, use available data")
- Journey tab = Finder: search box, kinds (All, Gear, Items, Quests, Rares, Creatures, NPCs, Places), Sort button cycling nearest / XP per minute / most XP / best gear / your level / name / zone. Each kind opens on its most useful sort.
- Sources: gear and item packs (D13), NPC pack quests and NPCs (D10), creature pack (D14), plus what Gary met (Discovery, POIs, gathering nodes, marked "seen").
- To stay quick, "All" without a search shows gear, quests, rares and places; creatures show around your level unless searched; the whole NPC pack only when searching. Up to 300 rows shown.

## Hub redesign: everything in the window (2026-11-13, Gary)
- Gary's choices: grouped sidebar, dark look with the class color as accent (now the default; Settings can turn it off), resizable window (860x520 to 1400x1000, saved per character).
- Sidebar groups: Home; Explore (Journey, Map, Waypoints, Rares, Rare alerts); Character (Hunter for hunters, Gear, Gear sets, Professions, Crafting, Macros); Town (Errands, Forecasts, Feed); Social (Chat, Sharing); Outrider (Settings, Modules, Characters, Advisor, Status, Tools, All commands).
- Controls run the same code as the typed command (UI.Run -> ns.Slash:Run), so a button and a slash command can never behave differently. All commands lists every /ride command with a box for its arguments, so nothing needs the chat line.
- The top bar's search box opens Journey with that search. Home opens first.

## Suggestions suit the character (2026-11-13, Gary: race, level, faction and class aware, all classes)
- Quests: faction, class mask, race mask (new 9th pack field from Questie's requiredRaces; bit = raceID from UnitRace) and level, everywhere quests are suggested (Finder, Journey, quest pins, zone report).
- Zones (new Finder kind): maps with quests open to this character at green-to-orange level, so the other faction's zones never appear.
- NPCs and places: Discovery now stores each NPC's faction; the Finder hides NPCs and places of the other faction (NPC's own faction, else the NPC pack's, else the finder character's). Neutral ones show for everyone.
- Gear: faction and level in Nearby, class (armor, weapons, stat weights for all nine classes) in GearScore. Herbs: the guide's skill vs yours.
- Class tools: macro library packs exist for all nine classes; the Fight/Strike/Pet rotation generator is hunter-only so far.

## Class aware everywhere (2026-11-13, Gary: "dynamic, relevant to the character being played")
- One Class page per character, named and iconed for its class (Hunter, Mage...). It shows only that class's sections: Fight macros (hunter, mage, priest so far), hunter-only taming, pet and ammo, and a link to the class's macro library.
- Fight macros are data-driven per class (Modules/HunterFight.lua keeps its file name): HUNTER Fight/Strike/Pet, MAGE Fight (Frostbolt, else Fireball) and Strike (Frost Nova, Fire Blast, Arcane Explosion), PRIEST Fight (Shadow Word: Pain once per pull, Mind Blast, Holy Fire, Smite) and Heal (best heal on mouseover, friendly target or you). Mage and priest orders are unverified until their fight logs are read.
- Other classes' modules are hidden on the Modules page; Home shows the pet card only for classes with a pet; Professions shows only professions the character has.

## Hunter Fight order follows the guides (2026-11-13, Gary chose "guide order")
- Researched: warcrafttavern.com Forever hunter guide (BM: Aspect of the Hawk, Auto Shot with the pet sent in, Serpent Sting, Arcane Shot on cooldown; Wing Clip/Concussive when the pet loses threat), Classic/Forever leveling guides (Mark first; Serpent only when the mob lives long enough).
- Fight is now: pet in every press, Aspect of the Hawk before the pull, Hunter's Mark, Auto Shot, Serpent Sting, then Arcane Shot on cooldown. Concussive left the spam key (off by default; the Class page toggle puts it back after Mark). Distracting Shot stays out (pulls the mob off the pet).

## Money guide (2026-11-14)

Gary asked for a guide to the best way to make money at his level and for his professions, and chose the full
version ("Yes build it"): a Money hub page (Town group) ranking cited Forever gold guides (Data/Money.lua,
conquestcapped.com and leprestore.com, all unverified) by level, professions and faction, plus his own measured
gold per hour per kind of earning (skin, herb, ore, fish, cloth, mob loot), valued at auction price less 5% or
vendor price. Time is the gaps between loots, at most 5 minutes each; after 15 minutes his number replaces the
guide's. Read only: it never sells or buys.

## Family install (2026-11-14)

Gary's daughters want Outrider. `tools/family.ps1` builds `dist/family/Install-Outrider.cmd`: one file that
finds WoW Forever (registry, then common folders on every drive, then a folder picker) and copies Outrider plus
its data addons into `_forever_/Interface/AddOns` on that PC. It carries the private QuestieDB packs (GPLv3,
LICENSE-DATA.txt added; family use only, not for posting) and `Outrider_Data_Shared`: Gary's world knowledge
exported by `tools/export_shared.lua` from a copy of his SavedVariables (NPCs met, places, nodes, rare sightings,
spawn logs, rare profiles, prices, pet diets, travel links, catches; never characters, bags, gold, sessions or
logs). Modules/SharedData merges it once per export into the new account, never overwriting, lists only into
empty ones. The installer never runs on Gary's PC (WoW folder is written only by deploy.ps1).

## D-talents (2026-11-16): the talent advisor highlights, never learns
Gary asked for "the best" talent recommendation. Other Forever addons (zTalentPlanner, Forever Talent Manager) can spend points automatically on level-up. Outrider does not (rule 1, D18). It reads the talents, follows a cited levelling build (wowhandbook.com), rings the next points in the talent window, adds the plan to talent tooltips, says once per level when a point is ready, reports points spent off the plan, and gives the mage's reset at 40. Gary spends each point himself. Default builds: hunter Beast Mastery, priest Shadow, mage Arcane to 39 then Frost. The research is summarised in the P6 talent notes in this file's history.

## D-heal: click-to-heal bars with assignments (2026-11-16)
Gary asked for HealBot-style bars (click a member's bar to heal them) plus assignments: pick the 2-3 players you're responsible for and ignore the rest. Modules/HealPanel.lua: SecureUnitButtonTemplate bars (unit + type/spell attributes, so the click casts; hard rule 1). Priest: left Heal (else Lesser Heal), right Renew, Shift-left Power Word: Shield, Shift-right Flash Heal; druid, paladin, shaman have their own; hunters get only the pet's bar with Mend Pet. Assigned names are per character; with any of them in the group only they (and you, by default) get bars. Layout changes wait for combat to end; health in combat goes to the bar as-is (secret = display only). Steps aside for HealBot, VuhDo, Grid2, Clique, NeoHeal, Healium, Cell. Shown in a group by default (/ride heal always|group|off).

## D-classfight: Fight macros for every class (2026-11-16)
Gary: "exactly the same thing for every single class". Modules/ClassFight.lua adds warrior, rogue, warlock, druid, paladin and shaman to the Fight/Strike/Heal builder, and self-buff lines (only while the buff is missing) for mage and priest too. Orders from the WoW Forever levelling guides (Warcraft Tavern per class, Method for shaman, read 2026-11-16). Forever names are tried first (Bane of Agony, Holy Strike, Primal Bite, Shank). Rules from the hunter's measurements: once-per-pull castsequences, cooldowns, filler last; reactive strikes (Overpower, Revenge, Execute) on key 2 so a refused press never blocks key 1. Druid forms use [form:N] numbers read from the stance bar, rewritten when forms change. All unverified until each class's fight log is read.

## D-census: who's playing (2026-11-17, Claude)

Gary asked for the most common level, class, race and profession on the realm.
Census counts players from /who results (one search per press of Gary's, the
server returns at most 50 a search, full ones split by level then class), from
players seen around him (mouseover, target, nameplates, group, guild roster)
and professions only from profession links in chat (the game shows nobody's
professions). Names stay on this PC, 30 days; the advisor snapshot holds counts
only. Steps aside for CensusPlus. Open: whether the Who window pops open on
every search on Forever; the log will tell.

## D-people: players & guilds page (2026-11-17, Claude)

Gary asked to pick a counted player and whisper or invite them, and to search
and catalog guilds. The Players & guilds page lists everyone Census counted
(filter by name, guild, zone, class, level). Whisper only opens the chat box
with /w Name (Gary writes and sends); group and guild invites go out on his
click (guild invite only when his rank can invite). Guilds are cataloged from
the guild tags Census sees; a guild or zone /who search is one press each.
"Where" is the zone where the player was last seen, so it can be out of date.

## D-mapreveal: full map data from the client's tables (2026-11-17, Gary OK'd the fetch)

Revealing unexplored map areas needs the game's full list of map overlays,
which the client only gives per character for areas already explored. Gary
said yes to fetching the game's own WorldMapOverlay, WorldMapOverlayTile and
UiMapXMapArt tables from wago.tools for the exact Forever build
(1.60.1.70938). tools/import_map_overlays.py turns them into
Data/MapOverlays.lua (45 zones, 572 areas, ~20 KB). This is client data for the
build Gary runs, not community guesses. After a Forever patch that redraws
zones, fetch the new build's tables and rerun the tool. MapReveal also keeps
recording every character's explored areas, which covers any map the file misses.

## D-quests: quest objectives pack (2026-11-17)

Gary asked to build every quest's objectives into Outrider from the Questie
database. Same private route as D10/D13-D15: `tools/import_questie_quests.py`
reads QuestieDB's Forever data (saved zip) into the git-ignored load-on-demand
addon `private/Outrider_Data_Quests` (5232 quests: objectives with spawn
points, turn-ins, 255 objects that give quests; ~1.1 MB). Gary, 2026-11-17:
"be sure it gets installed if anyone else downloads and runs Outrider": it
ships in family/public builds like the other QuestieDB packs (Q3: GPLv3 text
and attribution note added by tools/family.ps1), so Install-Outrider and
Update Outrider install it.
QuestObjectives pins the unfinished objectives of quests in the log on the
world map and minimap, and alerts when the mouse passes over a quest object
(saving that spot as seen on Forever). Installed on Gary's PC with his OK
(`--deploy`, 2026-11-17).

## D-combo: combined keys and the modifier convention (2026-11-20, Claude, from Gary's ask)

Gary asked for fewer macros that combine the best sequences, with scripts if they help. Scripts in a macro can read state but cannot cast or choose a spell (protected; rule 1), and Python can only run outside the game, so the combining is done with standard macro conditions the player holds: plain press = the most used layer, Shift = the second, Ctrl = the third, Alt = the fourth (Recover: Shift bandages yourself; Team: Shift sets focus, Ctrl clears). Five keys per class (Stop, Save, Burst, Recover, Team) from Data/ComboKeys.lua, spell names checked against Data/SpellInfo.lua; Wyvern Sting and Elemental Mastery left out (not in our cited data). Singles a key covers are hidden in the tree by default (Show singles). The fight rotation stays in Fight (castsequence built offline by tools/build_fight_plans.lua).

## D-bagswap: moving items for a bag swap (2026-11-20, Claude, Gary asked)

One press of Bag Swap moves the items of the smallest bag into free slots elsewhere, one move every 0.2 s, then puts the new bag in. Moving items and placing a bag are not protected actions (bag-sort addons and Blizzard's Clean Up do the same); the whole run starts only from Gary's press, runs only out of combat, stops when a fight starts, and never sells, deletes or drops anything. Rule 1 (no automation of protected actions) is unchanged.

## D-standalone: no other addon named on screen (2026-11-20, Gary)
Outrider needs no other addon (no `## Dependencies`/`RequiredDeps` in the TOC; `OptionalDeps` only orders loading). Gary: "it needs to be standalone ... lets get rid of in app mentions of other addons". Player-facing text never names another addon; detection, hooks and `yieldsTo` (hard rule 8) stay in code, and names stay in the log and comments only. The optional extra-picks bridge (Modules/GearQuestBridge.lua) is off-screen-named "Extra upgrade picks"; without it the Gear page uses Outrider's own packs.

## D-layout: grouped by task, twin pages as tabs (2026-11-20, Gary)
Gary: "lets look at how all the pages are grouped ... make a more logical grouping ... use all best practice ui/ux design principles". He approved the 21-entry layout (Home, Find, Alerts; World; Character; Professions; Gold; Social; Advisor, Settings, Help at the bottom). Merged pages keep their own page ids and builders and show as sub-tabs (Hub.SUBS); every old id still opens, so links and commands don't change. Rule from here: one place per feature, settings on the page they change, Settings holds only addon-wide options (look, info bar, bags, tooltips, layouts, backup). The macro switches moved to an Options panel on the Macros page (2026-11-20).

## D-leveling: Wowhead's Forever guides as the leveling source (2026-11-21, Gary)
Gary: "make sure all our leveling guidance matches up with this information" (wowhead.com/forever/guides/leveling). Data/Leveling.lua holds what those guides state (zones, places, the Cozy Sleeping Bag chain) and Data/Talents.lua the Wowhead warrior and shaman builds; all verified = false. Order of trust everywhere: what Gary's characters saw > the guides > Classic or NPC-pack data. The guides render with JavaScript, so they are read in the browser pane, not with a plain fetch. Earlier sources (wowhandbook.com hunter/priest/mage builds, foreverdb.net dungeon ranges, transport guides) stay where Wowhead says nothing different.

## D-trust: which map source wins (2026-11-21, measured)
tools/poi_audit.lua against 238 NPCs Gary's characters talked to or stood next to: the NPC pack (QuestieDB) was wrong 1% of the time (160 checked), Wowhead's guide data 7% (45 checked). Order everywhere (map pins, nearest, Your trainers): Gary's own sightings > NPC pack > guides; the guides only fill NPCs the pack lacks. Re-run the audit before a release and after new data lands. Class spells: the trainer's own list beats the typed-in SpellInfo, which is labelled "estimate" until the trainer has been opened once.
- 2026-11-23: ForeverDB (github.com/foreverfraddons/forever-db, GPLv3 merge of the WoW Forever client tables, AllTheThings, QuestieDB, VMaNGOS, cMaNGOS, pfQuest, Drop Tables CC BY-SA 4.0 and in-game recordings) is now an import source, fetched with Gary's OK (`py tools/foreverdb.py --fetch`, saved in private/foreverdb-source with its LICENSE-DATA.txt). Used for gear sources and drop chances (tools/import_gear.py) and Forever NPC positions (tools/import_questie.py). Not used: GearQuest (All Rights Reserved), Wowhead (terms forbid scraping), Pawn scales (CC BY-NC-ND). Credit ForeverDB and Drop Tables in the data-pack notes when the packs are next published.
- 2026-11-23: The way-there dots draw only verified ground (walked trails, shipped trails, creature patrols) that reaches within 50 yards of the destination; no straight guesses (Gary: "only mark paths that you can verify").

## D-sim: a practice sim inside the addon (2026-12-04, Gary)
Gary: "it should also have a damage/heal/tank sim like this" (a web sim with dummies, an action bar on 1-= and Start on Enter). Built in game as a Hub page (Character, Your class, Practice sim; /ride sim): engine Modules/SimCore.lua (pure, specced), page Modules/Sim.lua. Spell numbers from the tooltips (TalentSim.Spell) and costs from GetSpellPowerCost; stats from the client. Test settings Outrider chose, labelled as such on the page: dummies of 30,000 health, a tank-test dummy swing every 2 s for 5% of your health before armor, scripted party damage in the healing test, ticks every 3 s, spell crits x1.5. Rule 1: nothing is cast; the page reads key presses only while shown and out of combat, keeps only the keys it uses (1-=, Tab, R, Enter) and lets the rest through. Not counted: procs, talents that change spells, threat, resistances, movement.
