-- tools/svload.lua
-- Loads a SavedVariables file of any size into a table of its globals.
--   local SV = dofile("tools/svload.lua")
--   local env, err = SV.Load(path)
--
-- Lua 5.1 keeps every distinct string and number of one function in a constant
-- table of at most 262,143 entries, and a SavedVariables file is one function.
-- A file past that fails with "constant table overflow" (WoW's own loader too,
-- 2026-12-13). Here, when a plain load fails that way, every table that opens at
-- depth 2 to MAX_WRAP is wrapped in its own function, (function() return { ...
-- } end)(), so each part gets its own constant table. Same values, nothing
-- dropped. WoW writes one key or value per line, and strings escape newlines,
-- so a line ending in "{" always opens a table.

local SV = { MAX_WRAP = 6 }

local function readAll(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local text = f:read("*a")
  f:close()
  return text
end

function SV.Wrap(text)
  local out, depth = {}, 0
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed:sub(1, 1) == "}" then
      if depth >= 2 and depth <= SV.MAX_WRAP then
        line = line:gsub("}", "} end)()", 1)
      end
      depth = depth - 1
      out[#out + 1] = line
    elseif trimmed:sub(-1) == "{" then
      depth = depth + 1
      if depth >= 2 and depth <= SV.MAX_WRAP then
        -- strip the line end (WoW writes CRLF) and the "{", then reopen it inside a function
        line = line:gsub("%s*$", "")
        line = line:sub(1, #line - 1) .. "(function() return {"
      end
      out[#out + 1] = line
    else
      out[#out + 1] = line
    end
  end
  return table.concat(out, "\n")
end

local function run(chunk)
  local env = {}
  setfenv(chunk, env)
  local ok, err = pcall(chunk)
  if not ok then return nil, "SavedVariables file did not run: " .. tostring(err) end
  return env
end

-- env (the file's globals) or nil, err. wrapped is true when the file needed wrapping.
function SV.Load(path)
  local text, err = readAll(path)
  if not text then return nil, err end
  local chunk, lerr = loadstring(text, "=" .. tostring(path))
  if chunk then return run(chunk) end
  if not tostring(lerr):find("constant table overflow", 1, true) then return nil, lerr end
  chunk, lerr = loadstring(SV.Wrap(text), "=" .. tostring(path))
  if not chunk then return nil, lerr end
  local env, rerr = run(chunk)
  return env, rerr, true
end

-- Archived entries of one dataset, packed and open, oldest first
-- (Core/Archive.lua keeps them packed as "OAP1:<count>:<encoded list>" chunks).
local Serialize
function SV.ArchiveRows(global, name)
  local a = type(global) == "table" and global.archive
  local out = {}
  if type(a) ~= "table" then return out end
  local packed = type(a.packed) == "table" and a.packed[name]
  if type(packed) == "table" and #packed > 0 then
    if not Serialize then
      local ns = {}
      assert(loadfile("addon/Outrider/Core/Serialize.lua"))("Outrider", ns)
      Serialize = ns.Serialize
      Serialize.MAX_LEN = 2 ^ 30
    end
    for _, chunk in ipairs(packed) do
      local body = type(chunk) == "string" and chunk:match("^OAP1:%d+:(.*)$")
      local list = body and Serialize.Decode(body)
      for _, e in ipairs(type(list) == "table" and list or {}) do out[#out + 1] = e end
    end
  end
  local open = type(a.sets) == "table" and a.sets[name]
  for _, e in ipairs(type(open) == "table" and open or {}) do out[#out + 1] = e end
  return out
end

-- would WoW's loader (plain Lua 5.1) accept this text as it is?
function SV.Fits(text)
  local chunk, err = loadstring(text)
  return chunk ~= nil, err
end

return SV
