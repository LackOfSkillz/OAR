-- Macro library and installer (P4-03, P4-04). Spellbook data is the mock's.
local T, mock = ...

local function session(opts)
  local game = mock.new(opts)
  local ns = game:loadAddon()
  game:login()
  ns.Modules:SetEnabled("AutoCheck", false)
  return game, ns, ns.MacroLibrary
end

local function entry(ns, id)
  for _, e in ipairs(ns.Data:All("macro")) do if e.id == id then return e end end
end

T.describe("macro library", function()
  T.it("lists hunter + general macros with states from the spellbook and level", function()
    local game, ns, L = session()
    local names = {}
    for _, e in ipairs(L:Entries()) do names[e.id] = L:State(e) end
    T.eq(names["hunter-autoshot"], "ready")
    T.eq(names["hunter-aimed-multi"], "needs Aimed Shot")
    T.ok(names["all-mount"] ~= nil, "general macros show for every class")
  end)

  T.it("installs a per-character macro, tracks it, and shows installed", function()
    local game, ns, L = session()
    local e = entry(ns, "hunter-autoshot")
    T.ok(L:Install(e))
    T.eq(game.macros[1].name, "AutoShot")
    T.ok(game.macros[1].perChar)
    T.eq(L:State(e), "installed")
  end)

  T.it("never overwrites a macro Gary made with the same name", function()
    local game, ns, L = session({ macros = { { name = "AutoShot", icon = 1, body = "/say mine", perChar = true } } })
    local ok, msg = L:Install(entry(ns, "hunter-autoshot"))
    T.no(ok)
    T.contains(msg, "didn't make")
    T.eq(game.macros[1].body, "/say mine")
  end)

  T.it("never overwrites or deletes player-edited text even when force is requested", function()
    local game, ns, L = session()
    local e = entry(ns, "hunter-autoshot")
    T.ok(L:Install(e))
    game.macros[1].body = "/say personal edit"
    T.eq(L:State(e), "changed")
    local ok, why = L:Install(e, true)
    T.no(ok)
    T.contains(why, "changed outside Outrider")
    T.eq(game.macros[1].body, "/say personal edit")
    ok, why = L:Remove(e)
    T.no(ok)
    T.contains(why, "player edits")
    T.eq(game.macros[1].body, "/say personal edit")
    T.ok(L:Settings().installed[e.name], "keep tracking the macro without touching it")
  end)
  T.it("a copy the game hands back with one of Outrider's lines missing is still Outrider's and gets updated", function()
    local game, ns, L = session()
    local e = { id = "test-fight", name = "Fight", body = "#showtooltip\n/cast [nocombat] Thorns\n/cast Wrath", scope = "char" }
    T.ok(L:Install(e))
    -- Gary, 2026-11-23: Sheer's Fight came back without its Thorns line
    game.macros[1].body = "#showtooltip\n/cast Wrath"
    T.eq(L:State(e), "changed")
    T.ok(L:Install(e), "only Outrider's own lines: rewritten")
    T.eq(game.macros[1].body, L:Settings().installed.Fight.body)
    -- an older text Outrider wrote counts too
    local newer = { id = "test-fight", name = "Fight", body = "#showtooltip\n/cast Moonfire", scope = "char" }
    T.ok(L:Install(newer))
    game.macros[1].body = L:Settings().installed.Fight.prev[1]
    T.ok(L:Install(newer), "an earlier Outrider text")
    -- a line Gary typed still blocks it
    game.macros[1].body = "#showtooltip\n/say charge!\n/cast Moonfire"
    T.no(L:Install(newer))
    T.eq(game.macros[1].body, "#showtooltip\n/say charge!\n/cast Moonfire")
  end)
  T.it("force cannot claim someone else's same-named macro", function()
    local game, ns, L = session({ macros = { { name = "AutoShot", icon = 1, body = "/say mine", perChar = true } } })
    local e = entry(ns, "hunter-autoshot")
    local ok, why = L:Install(e, true)
    T.no(ok)
    T.contains(why, "didn't make")
    T.eq(game.macros[1].body, "/say mine")
  end)
  T.it("refuses in combat and when slots are full", function()
    local game, ns, L = session()
    game.combat = true
    T.no(L:Install(entry(ns, "hunter-autoshot")))
    game.combat = false
    for i = 1, 30 do game.macros[i] = { name = "m" .. i, body = "", perChar = true } end -- the game holds 30 (wowmock)
    local ok, msg = L:Install(entry(ns, "hunter-autoshot"))
    T.no(ok)
    T.contains(msg, "no free character macro slot")
  end)

  T.it("the tame macro fills its target from the watchlist; Remove deletes only ours", function()
    local game, ns, L = session()
    game:slash("watch Mystmane")
    local e = entry(ns, "hunter-tame-rare")
    T.eq(L:State(e), "ready")
    T.ok(L:Install(e))
    T.contains(game.macros[1].body, "/targetexact Mystmane")
    T.ok(L:Remove(e))
    T.eq(#game.macros, 0)
  end)

  T.it("the Macros tab shows the list and installs on click", function()
    local game, ns = session()
    game:slash("")
    ns.Hub.frame.tabBar:Select("macros")
    local p = ns.Hub.byId.macros.panel
    local item
    for _, it in ipairs(ns.MacroTree:Items("pve")) do if it.id == "hunter-autoshot" then item = it end end
    T.ok(item, "the library macro is in the tree")
    p:ShowItem(item)
    T.contains(p.detail.text:GetText(), "Cast Auto Shot (a second press won't stop it)")
    p.detail.pick.__scripts.OnClick(p.detail.pick)
    T.eq(game.macros[1].name, "AutoShot")
    T.ok(game.cursorMacro, "picked up onto the cursor")
    T.eq(#ns.Errors.list, 0)
  end)
end)

T.describe("macro export and import", function()
  T.it("round trip: export on one hunter, import on another, text filled locally", function()
    local game, ns, L = session()
    T.ok(L:Install(entry(ns, "hunter-autoshot")))
    local s = L:Export()
    T.contains(s, "OTR1:")
    local g2 = mock.new({ name = "Alt", savedVariables = game:logout() })
    local ns2 = g2:loadAddon()
    g2:login()
    local n, skipped = ns2.MacroLibrary:Import(s)
    T.eq(n, 1)
    T.eq(#skipped, 0)
    T.eq(g2.macros[#g2.macros].name, "AutoShot")
  end)

  T.it("rejects duplicated and oversized imported macro ID lists before making changes", function()
    local game, ns, L = session()
    local duplicates = ns.Serialize.Export({
      kind = "macros", v = 1, ids = { "hunter-autoshot", "hunter-autoshot" }
    })
    local n, reason = L:Import(duplicates)
    T.eq(n, nil)
    T.contains(reason, "duplicate")
    T.eq(#game.macros, 0)
    local ids = {}
    for i = 1, 121 do ids[i] = "unknown-" .. tostring(i) end
    local oversized = ns.Serialize.Export({ kind = "macros", v = 1, ids = ids })
    n, reason = L:Import(oversized)
    T.eq(n, nil)
    T.contains(reason, "size")
    T.eq(#game.macros, 0)
  end)

  T.it("a priest importing hunter macros skips them; broken strings are refused", function()
    local game, ns, L = session()
    L:Install(entry(ns, "hunter-autoshot"))
    local s = L:Export()
    local g2 = mock.new({ name = "Zeil", class = "PRIEST" })
    local ns2 = g2:loadAddon()
    g2:login()
    local n, skipped = ns2.MacroLibrary:Import(s)
    T.eq(n, 0)
    T.contains(skipped[1], "not for this class")
    T.no(ns2.MacroLibrary:Import(s:sub(1, #s - 5)))
  end)
end)

T.describe("class packs", function()
  T.it("priest and mage packs validate and show only on those classes", function()
    local g = mock.new({ class = "PRIEST" })
    local ns = g:loadAddon()
    g:login()
    local n = 0
    for _, e in ipairs(ns.MacroLibrary:Entries()) do
      T.ok(e.class == "PRIEST" or e.class == "ALL", e.id)
      if e.class == "PRIEST" then n = n + 1 end
      T.eq(ns.MacroEngine.Errors(ns.MacroEngine.Fill(e.body, { FOOD = "x", DRINK = "y", MOUNT = "z" })), 0, e.id)
    end
    T.ok(n >= 8)
    local g2 = mock.new({ class = "MAGE" })
    local ns2 = g2:loadAddon()
    g2:login()
    local m = 0
    for _, e in ipairs(ns2.MacroLibrary:Entries()) do if e.class == "MAGE" then m = m + 1 end end
    T.ok(m >= 8)
  end)
end)
