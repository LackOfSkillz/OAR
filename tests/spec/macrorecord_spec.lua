-- Bug 2026-12-04 ("even after reload no dragging happens", hunter keys):
-- early at login the game lists no macros yet; Outrider forgot its record of
-- Fight, Strike and Pet, then treated them as the player's and refused them.
local T, mock = ...

local function points(n) return { { name = "t", tier = 1, column = 1, rank = n, max = n } } end
local function hunter(macros)
  local game = mock.new({ class = "HUNTER", level = 24, macros = macros })
  game.spells = {}
  for i, n in ipairs({ "Auto Shot", "Raptor Strike", "Serpent Sting", "Arcane Shot", "Hunter's Mark", "Aspect of the Hawk",
    "Call Pet", "Revive Pet", "Mend Pet", "Wing Clip", "Mongoose Bite", "Multi-Shot", "Freezing Trap" }) do
    game.spells[i] = { name = n, id = 300 + i }
  end
  game.talents = { { name = "Beast Mastery", talents = points(11) }, { name = "Marksmanship", talents = points(0) }, { name = "Survival", talents = points(0) } }
  game.items = { [2504] = { name = "Worn Shortbow", equipLoc = "INVTYPE_RANGED", class = 2, subclass = 2 } }
  game.worn = { [18] = 2504 }
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  game:advance(3)
  return game, ns
end

local function dragKey(game, ns, name)
  ns.Hub:Toggle()
  ns.Hub:ShowTab("macros")
  local p = ns.Hub.byId.macros.panel
  for _, b in ipairs(p.keys.btns) do
    if b:IsShown() and b.item and b.item.name == name then
      game.cursorMacro = nil
      b:GetScript("OnDragStart")(b)
      return game.cursorMacro, p.detail.msg.__text or (p.detail.msg.GetText and p.detail.msg:GetText())
    end
  end
end

T.describe("macro records", function()
  T.it("an empty macro list early at login keeps Outrider's record", function()
    local game, ns = hunter()
    local L = ns.MacroLibrary
    local e = ns.HunterFight:Entry("ranged")
    T.ok(L:Install(e))
    local saved = game.macros
    game.macros = {} -- the game hasn't shown its macros yet
    L:State(e)
    T.ok(L:Settings().installed[e.name], "still on record")
    game.macros = saved
    T.eq(L:State(e), "installed")
    -- really deleted, with other macros listed: forgotten
    game.macros = { { name = "Other", body = "/sit", perChar = true } }
    L:State(e)
    T.eq(L:Settings().installed[e.name], nil)
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("a lost record: Outrider's own Fight text is taken back and drags", function()
    local game, ns = hunter()
    local L = ns.MacroLibrary
    local e = ns.HunterFight:Entry("ranged")
    T.ok(L:Install(e))
    L:Settings().installed[e.name] = nil -- what the login bug did
    local cursor = dragKey(game, ns, "Fight")
    T.ok(cursor and cursor > 0, "on the cursor")
    T.ok(L:Settings().installed.Fight, "record restored")
    T.eq(#ns.Errors.list, 0)
  end)

  T.it("the player's own macro called Fight: dragged as it is, never overwritten", function()
    local mine = { { name = "Fight", icon = "x", body = "/say my own fight", perChar = true } }
    local game, ns = hunter(mine)
    local cursor = dragKey(game, ns, "Fight")
    T.eq(cursor, 1, "their macro on the cursor")
    T.eq(game.macros[1].body, "/say my own fight", "untouched")
    T.eq(ns.MacroLibrary:Settings().installed.Fight, nil)
    T.eq(#ns.Errors.list, 0)
  end)
end)
