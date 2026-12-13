-- Core/Archive.lua
-- Where collected data goes instead of being deleted (owner data preservation
-- override and retention decision 2026-11-24,
-- docs/blueprint/OWNER_DIRECTIVE_DATA_PRESERVATION.md; review OI01-R01..R04).
--
-- Contract (v2):
--   ns.Archive:Move(dataset, list, index, ctx) -> ok, err
--       copy list[index] into the archive, confirm the write, and only then
--       remove it from the working list. On any failure the row stays where it
--       was and ok is false, so a `while #list > CAP and Archive:Shift(...)`
--       loop simply stops: no data is lost and nothing loops forever.
--   ns.Archive:Shift(dataset, list, ctx)  = Move(dataset, list, 1, ctx)   (oldest)
--   ns.Archive:Pop(dataset, list, ctx)    = Move(dataset, list, #list, ctx)
--   ns.Archive:Put(dataset, row, ctx)     archive a row that is leaving by
--       another route (the caller removes it only when ok is true)
--   ns.Archive:Rows(dataset, char)        archived entries, oldest first (char filter optional)
--   ns.Archive:Restore(dataset, fn)       calls fn(entry) for each entry, so a
--       module can put rows back into its own store; the archive keeps its copy
--   ctx = { path = "<logical saved-data path>", keys = { npcID = 1, ... },
--           scope = "account" | "char" }
--
-- An entry is { id, path, keys, scope, char, at, row }. `row` is the original table,
-- copied at the moment it was archived (a snapshot); path + keys say exactly
-- where it came from, so it can be put back.
-- Storage: Outrider_DB.global.archive = { v = 2, sets = { [dataset] = { entry, ... } } }.
-- A saved value of the wrong type is never overwritten: it moves, unchanged, to
-- Outrider_DB.global.archiveDamaged with the path it was found at.

local _, ns = ...
local Archive = { V = 2, warned = {} }
ns.Archive = Archive

local function g() return ns.db and ns.db.global end

-- keep a damaged value, unchanged, with where it was found
function Archive:KeepDamaged(path, value)
  local root = g()
  if not root then
    -- saved data not ready: wait in the pending list (flushed after DB init)
    ns.damagedPending[#ns.damagedPending + 1] = { path = path, value = value }
    return true
  end
  -- the same damaged value seen again this session is already kept
  local sig = tostring(path) .. "|" .. type(value) .. "|" .. tostring(value)
  Archive.keptThisSession = Archive.keptThisSession or {}
  if type(value) ~= "table" and Archive.keptThisSession[sig] then return true end
  Archive.keptThisSession[sig] = true
  -- no cap: only values that were already saved reach this (incoming messages,
  -- packs, pasted codes and API results are rejected by their callers, review
  -- OI01-R10), and a saved value is always kept (review OI01-R12)
  local d = root.archiveDamaged
  if d ~= nil and type(d) ~= "table" then
    d = { { path = "archiveDamaged", value = d, at = time() } }
  end
  d = d or {}
  root.archiveDamaged = d
  d[#d + 1] = { path = path, value = value, at = time() }
  return true
end

-- values found damaged before the saved data was ready (ns.KeepBad, Init.lua)
function Archive:FlushPending()
  local list = ns.damagedPending
  if type(list) ~= "table" or #list == 0 or not g() then return 0 end
  ns.damagedPending = {}
  for _, d in ipairs(list) do self:KeepDamaged(d.path, d.value) end
  return #list
end

-- the v2 sets table; an older or damaged archive is kept aside, never dropped
function Archive:Sets()
  local root = g()
  if not root then return nil, "no saved data yet" end
  local a = root.archive
  if a ~= nil and (type(a) ~= "table" or a.v ~= Archive.V or type(a.sets) ~= "table") then
    self:KeepDamaged("archive", a)
    a = nil
  end
  if not a then
    a = { v = Archive.V, sets = {} }
    root.archive = a
  end
  return a.sets
end

local function report(dataset, err)
  if Archive.warned[dataset] then return end
  Archive.warned[dataset] = true
  if ns.Log then ns.Log:Warn("archive", "%s: row kept in place, archive write failed (%s)", tostring(dataset), tostring(err)) end
end

function Archive:Put(dataset, row, ctx)
  if row == nil then return false, "nothing to archive" end
  if type(dataset) ~= "string" or dataset == "" then return false, "no dataset name" end
  local sets, err = self:Sets()
  if not sets then return false, err end
  local list = sets[dataset]
  if list ~= nil and type(list) ~= "table" then
    self:KeepDamaged("archive.sets." .. dataset, list)
    list = nil
  end
  if not list then list = {} sets[dataset] = list end
  ctx = type(ctx) == "table" and ctx or {}
  -- a stable id per entry (session + counter) so a later lossless off-load can
  -- confirm exactly which entries it copied (docs/ARCHIVE_GROWTH.md)
  Archive.seq = (Archive.seq or 0) + 1
  -- a snapshot, not a reference: later edits to the source row (another module
  -- still holding it) can't change what was archived (review OI01-R09)
  local snap = type(row) == "table" and ns.CopyTable(row) or row
  local entry = { id = string.format("%s:%d", tostring(ns.session or "?"), Archive.seq), path = ctx.path,
    keys = type(ctx.keys) == "table" and ns.CopyTable(ctx.keys) or ctx.keys,
    scope = ctx.scope or "account", char = ns.db and ns.db.key, at = time(), row = snap }
  local n = #list
  list[n + 1] = entry
  if list[n + 1] ~= entry then return false, "write not confirmed" end
  return true
end

function Archive:Move(dataset, list, index, ctx)
  if type(list) ~= "table" then return false, "not a list" end
  index = index or 1
  local row = list[index]
  if row == nil then return false, "no row at " .. tostring(index) end
  local okCall, ok, err = pcall(self.Put, self, dataset, row, ctx)
  if not okCall then ok, err = false, ok end
  if not ok then report(dataset, err) return false, err end
  table.remove(list, index)
  return true
end

-- Keep a value that is about to be replaced (an old schema, say): the archive
-- first, the damaged-data list if that fails. True only when one of them
-- confirmed it. A caller that gets false must NOT replace the value (review
-- OI-FR03): it keeps the original and works on a copy that isn't saved.
function Archive:Preserve(dataset, value, ctx)
  local okPut, put, err = pcall(self.Put, self, dataset, value, ctx)
  if okPut and put then return true end
  local path = type(ctx) == "table" and ctx.path or dataset
  local okKeep, kept = pcall(self.KeepDamaged, self, path, value)
  if okKeep and kept then return true end
  report(dataset, (okPut and err) or put or "could not keep it")
  return false
end

-- Review OI-FR15: what a store collects while its old version can't be
-- archived. Staged rows are SAVED (parent[field .. "Staging"]), so a logout or
-- /reload loses nothing; once the old version is archived they are moved into
-- the new store (lists appended in order, counters kept at the larger value,
-- other values from the staging), and only then is the staging dropped.
local function mergeStaged(into, staged)
  for k, v in pairs(staged) do
    if k ~= "schema" and k ~= "recovery" then
      if type(v) == "table" and #v > 0 then
        into[k] = type(into[k]) == "table" and into[k] or {}
        for _, row in ipairs(v) do into[k][#into[k] + 1] = row end
      elseif type(v) == "number" and type(into[k]) == "number" then
        into[k] = math.max(into[k], v)
      elseif into[k] == nil or type(v) ~= "table" then
        into[k] = v
      end
    end
  end
  return into
end
Archive.MergeStaged = mergeStaged

-- parent[field] is the saved store; opts = { dataset, path, valid(s) -> bool,
-- fresh() -> a new store, merge(into, staged)? }. Returns the store to use and
-- whether it is the staging one (recovery).
function Archive:MigrateStore(parent, field, opts)
  local stageKey = field .. "Staging"
  local merge = opts.merge or mergeStaged
  local s = parent[field]
  local staged = type(parent[stageKey]) == "table" and parent[stageKey] or nil
  if opts.valid(s) then
    if staged then merge(s, staged) parent[stageKey] = nil end
    return s, false
  end
  if s ~= nil and not self:Preserve(opts.dataset, s, { path = opts.path, scope = "char" }) then
    -- the old store stays saved as it was; new rows go to the saved staging
    if not staged then staged = opts.fresh() parent[stageKey] = staged end
    staged.recovery = true
    return staged, true
  end
  local new = opts.fresh()
  if staged then merge(new, staged) end
  parent[field] = new
  if parent[field] == new then parent[stageKey] = nil end
  return new, false
end

-- ------------------------------------------------------------------ packing
-- Lua 5.1 loads a SavedVariables file as one function, and one function holds
-- at most 262,143 distinct strings and numbers. Past that, WoW's loader fails
-- with "constant table overflow" and Outrider starts with nothing (seen
-- 2026-12-13, at 36 MB and ~268,000 distinct values, nearly all of them in the
-- archive). So archived entries are kept packed: whole entries, encoded
-- losslessly by ns.Serialize into text chunks of about PACK_BYTES each, one
-- saved string per chunk. Same entries, same order, every field; a chunk is
-- written only after it decodes back to exactly what it holds, and the open
-- rows leave sets[dataset] only then. Nothing is summarised or dropped.
--   a.packed[dataset] = { "OAP1:<count>:<encoded list of entries>", ... }  (oldest first)
-- Packed entries come before the open ones (sets[dataset]) when read.
-- KEEP_OPEN datasets stay plain tables: the desktop companion reads them.
Archive.PACK_PREFIX = "OAP1:"
Archive.PACK_BYTES = 200000
Archive.KEEP_OPEN = { vanguardRuns = true }

local function packedRoot(create)
  local root = g()
  local a = root and root.archive
  if type(a) ~= "table" then return nil end
  if a.packed ~= nil and type(a.packed) ~= "table" then
    Archive:KeepDamaged("archive.packed", a.packed)
    a.packed = nil
  end
  if not a.packed and create then a.packed = {} end
  return a.packed
end

-- one encoded entry, or nil when it can't be encoded (it then stays open)
local function encodeEntry(S, e)
  local ok, text = pcall(S.Encode, e)
  if ok then return text end
end

-- the entries of one chunk, or nil, err
function Archive.Unpack(chunk)
  local S = ns.Serialize
  if type(chunk) ~= "string" or chunk:sub(1, #Archive.PACK_PREFIX) ~= Archive.PACK_PREFIX then return nil, "not a packed chunk" end
  local count, body = chunk:sub(#Archive.PACK_PREFIX + 1):match("^(%d+):(.*)$")
  if not body then return nil, "no entry count" end
  local keep = S.MAX_LEN
  S.MAX_LEN = math.max(keep, #body)
  local list, err = S.Decode(body)
  S.MAX_LEN = keep
  if type(list) ~= "table" then return nil, err or "not a list" end
  if #list ~= tonumber(count) then return nil, "entry count does not match" end
  return list
end

-- entries in a chunk, read from its header (no decoding)
function Archive.CountEntries(chunk)
  return type(chunk) == "string" and tonumber(chunk:match("^OAP1:(%d+):")) or 0
end

-- Pack the open entries of every dataset, oldest first, until budgetMs is used
-- (nil: no limit). Returns entries packed, chunks written.
function Archive:Pack(budgetMs)
  local S = ns.Serialize
  local sets = self:Sets()
  if not sets or not S then return 0, 0 end
  local clock = rawget(_G, "debugprofilestop")
  local t0 = clock and clock()
  local over = function() return budgetMs and t0 and (clock() - t0) > budgetMs end
  local names = {}
  for name, list in pairs(sets) do
    if type(list) == "table" and #list > 0 and not self.KEEP_OPEN[name] then names[#names + 1] = name end
  end
  table.sort(names)
  local packedN, chunks = 0, 0
  for _, name in ipairs(names) do
    local list = sets[name]
    while #list > 0 do
      if over() then return packedN, chunks end
      -- take entries from the front until the chunk is full or one can't be encoded
      local parts, n, size = { "{" }, 0, 0
      for i = 1, #list do
        local text = encodeEntry(S, list[i])
        if not text then break end
        n = n + 1
        parts[#parts + 1] = string.format("N%d;", n)
        parts[#parts + 1] = text
        size = size + #text
        if size >= self.PACK_BYTES then break end
      end
      if n == 0 then
        if not self.warned["pack:" .. name] then
          self.warned["pack:" .. name] = true
          if ns.Log then ns.Log:Warn("archive", "%s: an entry can't be packed, it stays open", name) end
        end
        break
      end
      parts[#parts + 1] = "}"
      local body = table.concat(parts)
      -- confirm: the chunk decodes to entries that encode exactly as the originals
      local chunk = self.PACK_PREFIX .. n .. ":" .. body
      local back = Archive.Unpack(chunk)
      local same = type(back) == "table" and #back == n
      if same then
        for i = 1, n do
          if encodeEntry(S, back[i]) ~= encodeEntry(S, list[i]) then same = false break end
        end
      end
      if not same then
        report("pack:" .. name, "a packed chunk did not read back the same")
        break
      end
      local store = packedRoot(true)
      local plist = store[name]
      if plist ~= nil and type(plist) ~= "table" then
        self:KeepDamaged("archive.packed." .. name, plist)
        plist = nil
      end
      if not plist then plist = {} store[name] = plist end
      plist[#plist + 1] = chunk
      if plist[#plist] ~= chunk then break end
      -- only now do the open entries leave
      local rest = {}
      for i = n + 1, #list do rest[#rest + 1] = list[i] end
      for i = #list, 1, -1 do list[i] = nil end
      for i, e in ipairs(rest) do list[i] = e end
      packedN, chunks = packedN + n, chunks + 1
      self.unpacked = nil
    end
  end
  return packedN, chunks
end

-- every packed entry of a dataset, decoded once per session (oldest first)
function Archive:PackedRows(dataset)
  local store = packedRoot(false)
  local plist = store and store[dataset]
  if type(plist) ~= "table" or #plist == 0 then return nil end
  self.unpacked = self.unpacked or {}
  local hit = self.unpacked[dataset]
  if hit and hit.n == #plist then return hit.rows end
  local rows, from = hit and hit.rows or {}, hit and hit.n or 0
  for i = from + 1, #plist do
    local list = Archive.Unpack(plist[i])
    for _, e in ipairs(list or {}) do rows[#rows + 1] = e end
  end
  self.unpacked[dataset] = { n = #plist, rows = rows }
  return rows
end

-- packed + open entries of a dataset, oldest first (the open list itself when nothing is packed)
function Archive:AllRows(dataset)
  local sets = self:Sets()
  local list = sets and sets[dataset]
  if type(list) ~= "table" then list = nil end
  local packed = self:PackedRows(dataset)
  if not packed then return list or {} end
  local out = {}
  for _, e in ipairs(packed) do out[#out + 1] = e end
  for _, e in ipairs(list or {}) do out[#out + 1] = e end
  return out
end

function Archive:Shift(dataset, list, ctx) return self:Move(dataset, list, 1, ctx) end
function Archive:Pop(dataset, list, ctx) return self:Move(dataset, list, type(list) == "table" and #list or 0, ctx) end

function Archive:Rows(dataset, char)
  local list = self:AllRows(dataset)
  if not char then return list end
  local out = {}
  for _, e in ipairs(list) do if e.char == char then out[#out + 1] = e end end
  return out
end

-- Review OI-FR02: what learning and reports read. The archived rows of one
-- dataset for THIS character (oldest first, as Shift moved them), then the
-- active list, as one array of references (nothing is copied or changed).
--   opts.char   character key (default: the current one); false = every character
--   opts.keys   only entries whose keys match ({ character = ... })
--   opts.where  function(row) -> bool, applied to both parts
--   opts.max    keep only the newest max rows (default MAX_HISTORY)
-- Limits (review OI-FR16), on purpose: this is a bounded working view, not a
-- history index. Archive files moved off the saved variables
-- (docs/ARCHIVE_GROWTH.md) are not read; long-term indexed history belongs
-- to the desktop Knowledge Vault (planned). A report about one play session
-- passes opts.where, so it gets that session's rows wherever they are,
-- before the bound applies; whole-history readers get the newest MAX_HISTORY
-- rows. Every call scans the archived list once; results without a where are
-- cached until either list changes length. Nothing is ever dropped here.
Archive.MAX_HISTORY = 5000
function Archive:WithActive(dataset, active, opts)
  opts = opts or {}
  local char = opts.char
  if char == nil then char = ns.db and ns.db.key end
  local out = {}
  -- cached while both lists keep their length (rows only ever move from the
  -- active list to the archive), so hot paths such as route times stay cheap
  local memoKey
  if not opts.where then
    local ks = {}
    for k, v in pairs(type(opts.keys) == "table" and opts.keys or {}) do ks[#ks + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(ks)
    local open = (self:Sets() or {})[dataset]
    local plist = (packedRoot(false) or {})[dataset]
    memoKey = table.concat({ dataset, tostring(char), tostring(open), type(open) == "table" and #open or 0,
      type(plist) == "table" and #plist or 0, tostring(active),
      type(active) == "table" and #active or 0, table.concat(ks, ","), tostring(opts.max) }, "|")
    Archive.memo = Archive.memo or {}
    local hit = Archive.memo[dataset]
    if hit and hit.key == memoKey then return hit.rows end
  end
  local list = self:AllRows(dataset)
  if type(list) == "table" then
    for _, e in ipairs(list) do
      local ok = type(e) == "table" and e.row ~= nil and (not char or e.char == char)
      if ok and type(opts.keys) == "table" then
        for k, v in pairs(opts.keys) do if type(e.keys) ~= "table" or e.keys[k] ~= v then ok = false break end end
      end
      if ok and (not opts.where or opts.where(e.row)) then out[#out + 1] = e.row end
    end
  end
  for _, r in ipairs(type(active) == "table" and active or {}) do
    if not opts.where or opts.where(r) then out[#out + 1] = r end
  end
  local max = opts.max or Archive.MAX_HISTORY
  if #out > max then
    local trimmed = {}
    for i = #out - max + 1, #out do trimmed[#trimmed + 1] = out[i] end
    out = trimmed
  end
  if memoKey then Archive.memo[dataset] = { key = memoKey, rows = out } end
  return out
end

function Archive:Restore(dataset, fn)
  local n = 0
  for _, e in ipairs(self:Rows(dataset)) do
    local ok = pcall(fn, e)
    if ok then n = n + 1 end
  end
  return n
end

-- total archived entries, for the perf report
function Archive:Count()
  local n = 0
  local sets = self:Sets()
  for _, list in pairs(sets or {}) do if type(list) == "table" then n = n + #list end end
  -- packed entries are counted from their chunks without decoding them
  for _, plist in pairs(packedRoot(false) or {}) do
    for _, chunk in ipairs(type(plist) == "table" and plist or {}) do
      n = n + Archive.CountEntries(chunk)
    end
  end
  return n
end
