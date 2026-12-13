-- UI/Pages/Review.lua
-- The character review page (Modules/Review.lua): a summary, the next steps
-- checklist (ticks itself off), then each area with what to fix, most
-- urgent first. Text and page buttons only.

local _, ns = ...
local UI = ns.UI
local R = ns.Review

local cur -- the review shown, worked out again on every refresh

local function colored(f)
  return string.format("|cff%s%s|r  %s", R.PRIO_COLOR[f.prio], R.PRIO_TEXT[f.prio], f.text)
end

local function refresh()
  local ok, r = pcall(R.Run, R)
  cur = ok and r or nil
  if not ok then ns.Log:Debug("Review", "review failed: %s", tostring(r)) end
end

local function summary()
  refresh()
  if not cur then
    return "No character record yet: Outrider saves one a few seconds after you log in. Come back in a moment."
  end
  local d, ctx = cur.record, cur.ctx
  local counts = { 0, 0, 0, 0 }
  for _, f in ipairs(cur.all) do counts[f.prio] = counts[f.prio] + 1 end
  local who = d.who or {}
  local lines = {
    string.format("Level %s %s.%s", tostring(who.level or ctx.level or "?"), ctx.className or tostring(ctx.class or ""),
      cur.avg and string.format(" Average item level %.0f.", cur.avg) or ""),
    string.format("|cff%s%d urgent|r, |cff%s%d high|r, |cff%s%d medium|r, |cff%s%d low|r.",
      R.PRIO_COLOR[1], counts[1], R.PRIO_COLOR[2], counts[2], R.PRIO_COLOR[3], counts[3], R.PRIO_COLOR[4], counts[4]),
    "|cff888888From the character record of " .. (d.at and date("%d %b %H:%M", d.at) or "?")
      .. " (it updates by itself as you play). Fixed rules over Outrider's data: Classic rules are marked.|r",
  }
  return table.concat(lines, "\n")
end

local function steps()
  if not cur then return "" end
  local lines = {}
  for _, s in ipairs(cur.steps) do
    lines[#lines + 1] = string.format("|cff%s[  ]|r %s", R.PRIO_COLOR[s.prio] or "ffffff", s.text)
  end
  for i, s in ipairs(cur.store.done or {}) do
    if i > 5 then break end
    lines[#lines + 1] = string.format("|cff40c040[done]|r |cff888888%s|r", s.text)
  end
  if #lines == 0 then return "|cff40c040Nothing urgent: you're in good shape.|r" end
  return table.concat(lines, "\n")
end

local function area(id)
  return function()
    if not cur then return "" end
    local list = cur.by[id] or {}
    if #list == 0 then return "|cff40c040Nothing to fix here.|r" end
    local lines = {}
    for _, f in ipairs(list) do
      lines[#lines + 1] = colored(f)
      if f.why then lines[#lines + 1] = "|cff888888      " .. f.why .. "|r" end
    end
    return table.concat(lines, "\n")
  end
end

local function open(tab) return function() ns.Hub:ShowTab(tab) end end

local BUTTONS = {
  gear = { { "Open Gear", open("gear") } },
  training = { { "Open your class page", open("class") } },
  bars = { { "Open Macros", open("macros") } },
  professions = { { "Open Professions", open("professions") } },
  talents = { { "Open Talents", open("talentlab") } },
  quests = { { "Open Quests", open("quests") } },
}

ns.Hub:AddTab("review", "Review", function(p)
  local rows = {
    { "header", "Review" },
    { "note", summary },
    { "header", "Next steps" },
    { "note", steps },
    { "note", "|cff888888A step ticks itself off when the record shows it done. The last few are kept here.|r" },
  }
  for _, id in ipairs(R.AREAS) do
    rows[#rows + 1] = { "header", R.AREA_TITLE[id] }
    rows[#rows + 1] = { "note", area(id) }
    if BUTTONS[id] then rows[#rows + 1] = { "buttons", BUTTONS[id], plain = true } end
  end
  UI:FormPage(p, rows)
end)
