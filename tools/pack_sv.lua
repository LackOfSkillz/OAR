-- tools/pack_sv.lua
-- One-off, offline: packs the archive of a SavedVariables COPY with the addon's
-- own code (Core/Archive.lua Archive:Pack), writes the result next to it and
-- proves it, so a file WoW can no longer load becomes loadable again with
-- every value kept.
--   python tools/lua.py tools/pack_sv.lua <in Outrider.lua> <out Outrider.lua>
-- Never point <out> into the WoW folder: put it in backups\<stamp>\ and use
-- tools/backup-sv.ps1 -Restore <stamp> with the game closed.
-- Checks, all must pass or nothing is written:
--   1. plain Lua 5.1 loads the new text (what WoW's loader does)
--   2. every archived entry reads back, in order, encoding byte for byte as before
--   3. everything outside the archive is equal, value for value

local SV = dofile("tools/svload.lua")
local inPath, outPath = arg[1], arg[2]
if not inPath or not outPath then io.write("usage: pack_sv.lua <in> <out>\n") os.exit(2) end

local function clock() return os.clock() end
local t0 = clock()
local env, err = SV.Load(inPath)
if not env then io.write("cannot load: ", tostring(err), "\n") os.exit(1) end
io.write(string.format("loaded in %.1f s\n", clock() - t0))

-- the addon's Serialize and Archive on a bare namespace
local ns = { damagedPending = {} }
ns.CopyTable = function(t) return t end
local function addonFile(rel)
  local chunk = assert(loadfile("addon/Outrider/" .. rel))
  chunk("Outrider", ns)
end
_G.time = os.time
addonFile("Core/Serialize.lua")
addonFile("Core/Archive.lua")
local DB = env.Outrider_DB
assert(type(DB) == "table" and type(DB.global) == "table", "no Outrider_DB.global")
ns.db = { global = DB.global, key = "offline" }
local S = ns.Serialize

-- a fresh load to compare against afterwards
local before = assert(SV.Load(inPath))
local function archiveRows(global)
  local a = global.archive
  local out = {}
  for name, list in pairs(a and a.sets or {}) do
    out[name] = {}
    for _, chunk in ipairs(a.packed and a.packed[name] or {}) do
      for _, e in ipairs(assert(ns.Archive.Unpack(chunk))) do out[name][#out[name] + 1] = e end
    end
    for _, e in ipairs(list) do out[name][#out[name] + 1] = e end
  end
  return out
end

t0 = clock()
local n, chunks = ns.Archive:Pack(nil)
io.write(string.format("packed %d entries into %d chunks in %.1f s\n", n, chunks, clock() - t0))

-- ------------------------------------------------------------ write
local function str(s)
  return '"' .. s:gsub('[%z\1-\31"\\]', function(c)
    if c == "\\" then return "\\\\" elseif c == '"' then return '\\"'
    elseif c == "\n" then return "\\n" elseif c == "\r" then return "\\r"
    else return string.format("\\%03d", c:byte()) end
  end) .. '"'
end
local function num(v)
  if v == math.floor(v) and v > -2^53 and v < 2^53 then return string.format("%.0f", v) end
  return string.format("%.17g", v)
end
local function key(k)
  if type(k) == "string" then return "[" .. str(k) .. "]" end
  if type(k) == "number" then return "[" .. num(k) .. "]" end
  return "[" .. tostring(k) .. "]"
end
local out = {}
local function value(v)
  local t = type(v)
  if t == "string" then return str(v) elseif t == "number" then return num(v)
  elseif t == "boolean" then return tostring(v) end
  error("cannot write " .. t)
end
local function writeTable(tbl)
  out[#out + 1] = "{\n"
  for k, v in pairs(tbl) do
    if type(v) == "table" then
      out[#out + 1] = key(k) .. " = "
      writeTable(v)
      out[#out + 1] = ",\n"
    else
      out[#out + 1] = key(k) .. " = " .. value(v) .. ",\n"
    end
  end
  out[#out + 1] = "}"
end
local names = {}
for name in pairs(env) do names[#names + 1] = name end
table.sort(names)
out[#out + 1] = "\n"
for _, name in ipairs(names) do
  local v = env[name]
  if type(v) == "table" then
    out[#out + 1] = name .. " = "
    writeTable(v)
    out[#out + 1] = "\n"
  else
    out[#out + 1] = name .. " = " .. value(v) .. "\n"
  end
end
local text = table.concat(out)

-- ------------------------------------------------------------ prove
local fits, ferr = SV.Fits(text)
if not fits then io.write("FAIL: plain Lua 5.1 still can't load it: ", tostring(ferr), "\n") os.exit(1) end
local chunk = assert(loadstring(text))
local after = {}
setfenv(chunk, after)
chunk()

local function deepEq(a, b, path, skip)
  if type(a) ~= type(b) then return false, path end
  if type(a) ~= "table" then
    if a == b or (a ~= a and b ~= b) then return true end
    return false, path
  end
  for k, v in pairs(a) do
    if not (skip and skip[k]) then
      local ok, where = deepEq(v, b[k], path .. "." .. tostring(k))
      if not ok then return false, where end
    end
  end
  for k in pairs(b) do
    if not (skip and skip[k]) and a[k] == nil then return false, path .. "." .. tostring(k) .. " (added)" end
  end
  return true
end

-- 3. everything but the archive
for _, name in ipairs(names) do
  if name == "Outrider_DB" then
    for k, v in pairs(before.Outrider_DB) do
      if k ~= "global" then
        local ok, where = deepEq(v, after.Outrider_DB[k], "Outrider_DB." .. k)
        if not ok then io.write("FAIL: differs at ", where, "\n") os.exit(1) end
      end
    end
    local ok, where = deepEq(before.Outrider_DB.global, after.Outrider_DB.global, "global", { archive = true })
    if not ok then io.write("FAIL: differs at ", where, "\n") os.exit(1) end
  else
    local ok, where = deepEq(before[name], after[name], name)
    if not ok then io.write("FAIL: differs at ", where, "\n") os.exit(1) end
  end
end
-- 2. the archive, entry by entry
local a, b = archiveRows(before.Outrider_DB.global), archiveRows(after.Outrider_DB.global)
local total = 0
for name, list in pairs(a) do
  local other = b[name] or {}
  if #other ~= #list then io.write("FAIL: ", name, " has ", #other, " entries, expected ", #list, "\n") os.exit(1) end
  for i = 1, #list do
    if S.Encode(list[i]) ~= S.Encode(other[i]) then io.write("FAIL: ", name, " entry ", i, " differs\n") os.exit(1) end
  end
  total = total + #list
end
for name in pairs(b) do if not a[name] then io.write("FAIL: extra dataset ", name, "\n") os.exit(1) end end

local f = assert(io.open(outPath, "wb"))
f:write(text)
f:close()
io.write(string.format("OK: %d archive entries identical, everything else equal; plain Lua loads it; wrote %s (%d bytes)\n",
  total, outPath, #text))
