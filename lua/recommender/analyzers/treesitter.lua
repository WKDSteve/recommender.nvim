---@module 'recommender.analyzers.treesitter'
---Tree-sitter-based Lua chain analyzer. More precise than regex; requires the Lua parser.

local blacklist = require("recommender.blacklist")
local unique_names = require("recommender.chain_analyzer").unique_names

local M = {}

local ts = vim.treesitter

---@internal
---Extract the source text for a Tree-sitter node, tolerating a failed extraction.
---@param node TSNode
---@param src string
---@return string|nil
local function node_text(node, src)
  local ok, t = pcall(ts.get_node_text, node, src)
  return ok and t or nil
end

---@internal
---Collect all dotted chains from the buffer via Tree-sitter.
---A second `false` return means the analysis itself could not run (no Lua
---parser installed, a parse failure, or a broken query) -- distinct from a
---buffer that genuinely has no chains, which returns `{}, true`. Without
---this, "no parser installed" and "buffer has nothing to suggest" both come
---back as the same empty list, and a caller (`bindings/usrcmds.lua`) would
---report "No suggestions" either way -- exactly the shape ERR-11 forbids,
---since only one of those two causes is something the user can act on.
---@param bufnr integer
---@param bl string[]
---@return string[] chains
---@return boolean ok
local function collect_chains(bufnr, bl)
  local ok_parser, parser = pcall(ts.get_parser, bufnr, "lua")
  if not ok_parser or not parser then
    return {}, false
  end

  local ok_parse, trees = pcall(parser.parse, parser)
  if not ok_parse or not trees or #trees == 0 then
    return {}, false
  end

  local root = trees[1]:root()
  local src = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")

  -- Only the access node: the name of a called chain is a
  -- `dot_index_expression` too, so a second pattern for calls would count
  -- every call twice.
  local ok_q, query = pcall(ts.query.parse, "lua", "(dot_index_expression) @field")
  if not ok_q then
    return {}, false
  end

  local chains = {}
  for _, match in query:iter_matches(root, bufnr) do
    for _, capture in pairs(match) do
      -- `match:captures()` (what `iter_matches` yields per capture id) returns
      -- a list of nodes, not a single node -- normalize both shapes so this
      -- keeps working regardless of which one a given Neovim returns.
      local nodes = capture
      if type(capture) == "userdata" then
        nodes = { capture }
      end
      ---@cast nodes TSNode[]
      for _, node in ipairs(nodes) do
        local val = node_text(node, src)
        -- A plain dotted name only: a node holding a call or an index
        -- (`a.b().c`, `a[1].b`), or spanning lines, is no alias target.
        if val and val:match("^[%a_][%w_]*%.[%w_%.]+$") then
          if not blacklist.is_blacklisted(val, bl) then
            chains[#chains + 1] = val
          end
        end
      end
    end
  end

  return chains, true
end

---@internal
---Find the longest common prefix shared by all chains (min depth 2).
---@param chains string[]
---@return string|nil
local function common_prefix(chains)
  if #chains == 0 then
    return nil
  end

  local parts = vim.split(chains[1], ".", { plain = true })
  local depth = #parts

  for i = 2, #chains do
    local p = vim.split(chains[i], ".", { plain = true })
    depth = math.min(depth, #p)
    for j = 1, depth do
      if parts[j] ~= p[j] then
        depth = j - 1
        break
      end
    end
  end

  if depth < 2 then
    return nil
  end
  return table.concat(parts, ".", 1, depth)
end

---@internal
---Build sorted alias suggestions from already-counted chains. Split out of
---`M.analyze` so this half — filtering by threshold, deriving the shared-
---prefix alias, sorting — is exercised directly by tests regardless of
---whether a working Tree-sitter Lua grammar is actually installed (see
---`M._internal` below).
---@param counts table<string, integer>
---@param threshold integer
---@param custom_aliases table<string,string>
---@return {chain:string, count:integer, alias:string}[]
local function build_suggestions(counts, threshold, custom_aliases)
  local filtered = {}
  for chain, count in pairs(counts) do
    if count >= threshold then
      filtered[#filtered + 1] = { chain = chain, count = count }
    end
  end

  if #filtered == 0 then
    return {}
  end

  local chain_names = {}
  for _, v in ipairs(filtered) do
    chain_names[#chain_names + 1] = v.chain
  end
  local prefix = common_prefix(chain_names)

  local out = {}
  for _, item in ipairs(filtered) do
    local custom = custom_aliases and custom_aliases[item.chain]
    local name, target
    if custom then
      name, target = custom, item.chain
    elseif prefix and item.chain:sub(1, #prefix) == prefix then
      name, target = prefix:match("([%w_]+)$"), prefix
    else
      name, target = item.chain:match("([%w_]+)$"), item.chain
    end
    out[#out + 1] = { chain = item.chain, count = item.count, name = name, target = target, fixed = custom ~= nil }
  end

  unique_names(out)
  for i, e in ipairs(out) do
    out[i] = { chain = e.chain, count = e.count, alias = ("local %s = %s"):format(e.name, e.target) }
  end

  table.sort(out, function(a, b)
    return a.count > b.count
  end)
  return out
end

---Analyze the current buffer and return alias suggestions.
---A second `false` return means Tree-sitter itself could not analyze the
---buffer (see `collect_chains`) -- the empty/near-empty result that follows
---must not be read as "nothing to suggest" (ERR-11).
---@param threshold integer
---@param custom_aliases table<string,string>
---@param bl string[]
---@return {chain:string, count:integer, alias:string}[]
---@return boolean ok
function M.analyze(threshold, custom_aliases, bl)
  local bufnr = vim.api.nvim_get_current_buf()
  local counts = {}

  local chains, ok = collect_chains(bufnr, bl)
  for _, chain in ipairs(chains) do
    counts[chain] = (counts[chain] or 0) + 1
  end

  return build_suggestions(counts, threshold, custom_aliases), ok
end

--- The pure parts behind `M.analyze()`, exposed for `TESTS/treesitter_analyzer_spec.lua`.
--- Not part of the public API — they stay local to this module for callers and
--- may change shape without notice.
M._internal = {
  common_prefix = common_prefix,
  build_suggestions = build_suggestions,
  collect_chains = collect_chains,
}

return M
