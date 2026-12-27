---@module 'recommender.chain_analyzer'
---Factory for the regex-based chain analyzers (Lua, JavaScript, Python).
---The backends differ only in the identifier character class and in the
---rendered alias declaration, so both are parameters here and each backend
---file is a one-line `make(...)` call.

local blacklist = require("recommender.blacklist")

local M = {}

---@class recommender.ChainSpec
---@field ident string  Lua pattern character class body for one identifier char, e.g. `%w_`
---@field fmt string    `string.format` template taking the alias name then the chain, e.g. `local %s = %s`
---@field reserved table<string, true>|nil  words a chain may end in that no variable can be named

---@param ident string
---@return fun(line: string): string[]
local function make_extractor(ident)
  local two = ("([%s]+%%.[%s]+)"):format(ident, ident)
  local three = ("([%s]+%%.[%s]+%%.[%s]+)"):format(ident, ident, ident)
  return function(line)
    local out = {}
    for c in line:gmatch(three) do
      out[#out + 1] = c
    end
    for c in line:gmatch(two) do
      out[#out + 1] = c
    end
    return require("lib.lua.tables").dedup_list(out)
  end
end

---@internal
---Whether a part of `chain` starts with a digit. `3.14` or a version string in
---quotes matches the chain pattern, but no name starts with a digit, and
---`local 14 = 3.14` is not even valid code.
---@param chain string
---@return boolean
local function has_numeric_part(chain)
  return chain:find("^%d") ~= nil or chain:find("%.%d") ~= nil
end

---@class recommender.AliasEntry
---@field name string  wanted alias name
---@field target string  what the declaration assigns to it
---@field fixed boolean|nil  the name comes from `custom_aliases` and stays

---Make sure one name never stands for two targets: `vim.api` and `foo.api`
---would both be declared as `local api`, the second shadowing the first once
---both are inserted. A derived name in such a clash becomes the whole target
---(`vim_api`, `foo_api`); entries are renamed in place.
---@param entries recommender.AliasEntry[]
---@return nil
function M.unique_names(entries)
  local order = {}
  for i, e in ipairs(entries) do
    order[i] = e
  end
  -- The callers build their lists from `pairs()`; numbering must not depend on it.
  table.sort(order, function(a, b)
    return a.target < b.target
  end)

  local first, clash = {}, {}
  for _, e in ipairs(order) do
    if first[e.name] and first[e.name] ~= e.target then
      clash[e.name] = true
    end
    first[e.name] = first[e.name] or e.target
  end

  local taken = {}
  for _, e in ipairs(order) do
    if e.fixed or not clash[e.name] then
      taken[e.name] = e.target
    end
  end
  for _, e in ipairs(order) do
    if not e.fixed and clash[e.name] then
      local base = e.target:gsub("%.", "_")
      local name, n = base, 1
      while taken[name] and taken[name] ~= e.target do
        n = n + 1
        name = base .. "_" .. n
      end
      taken[name] = e.target
      e.name = name
    end
  end
end

---Build an analyzer module for one language.
---@param spec recommender.ChainSpec
---@return table analyzer  Module with `analyze(threshold, custom_aliases, bl, lines)`
function M.make(spec)
  assert(
    type(spec) == "table" and type(spec.ident) == "string" and type(spec.fmt) == "string",
    "chain_analyzer.make: spec needs string `ident` and `fmt`"
  )
  local extract_chains = make_extractor(spec.ident)
  local last_pat = ("([%s]+)$"):format(spec.ident)
  local analyzer = {}

  ---Analyze a buffer (or an explicit line list) and return alias suggestions.
  ---@param threshold integer
  ---@param custom_aliases table<string,string>
  ---@param bl string[]
  ---@param lines string[]|nil  Explicit lines to scan (e.g. concatenated project
  ---                            files for cwd scope); defaults to the current
  ---                            buffer's lines when omitted.
  ---@return {chain:string, count:integer, alias:string}[]
  function analyzer.analyze(threshold, custom_aliases, bl, lines)
    local counts = {}
    lines = lines or vim.api.nvim_buf_get_lines(0, 0, -1, false)

    for _, line in ipairs(lines) do
      for _, chain in ipairs(extract_chains(line)) do
        if not has_numeric_part(chain) and not blacklist.is_blacklisted(chain, bl) then
          counts[chain] = (counts[chain] or 0) + 1
        end
      end
    end

    local res = {}
    for chain, count in pairs(counts) do
      if count >= threshold then
        local custom = custom_aliases and custom_aliases[chain]
        local name = custom or chain:match(last_pat) or chain:gsub("%.", "_")
        -- `axios.delete` is a fine property, `const delete` a syntax error.
        if not custom and spec.reserved and spec.reserved[name] then
          name = chain:gsub("%.", "_")
        end
        res[#res + 1] = { chain = chain, count = count, name = name, target = chain, fixed = custom ~= nil }
      end
    end

    M.unique_names(res)
    for i, e in ipairs(res) do
      res[i] = { chain = e.chain, count = e.count, alias = spec.fmt:format(e.name, e.chain) }
    end

    table.sort(res, function(a, b)
      return a.count > b.count
    end)
    return res
  end

  return analyzer
end

return M
