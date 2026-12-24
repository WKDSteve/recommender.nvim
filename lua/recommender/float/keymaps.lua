---@module 'recommender.float.keymaps'
---Buffer-local keymaps for the Recommender float window. Navigation
---(j/k/arrows/mouse, by suggestion), <CR>-submits, and q/<Esc>-closes are
---handled by ui.kit's chooser itself -- this module only builds the <CR>
---handler passed into `rendering.open()` and attaches the extra actions
---chooser doesn't know about (y/A/<BS>/U/?), which read the highlighted
---suggestion via `kit.chooser.current_item()` without submitting/closing the
---picker.
---
---Those five are declared through `lib.nvim.bindings.keymap`'s registry, so
---`float_keymaps = { yank = "Y" }` moves one and `= false` drops one -- they
---were fixed single letters before, which is a problem in a buffer where `A`
---and `U` are also perfectly ordinary Vim keys somebody may want back. The
---`?` help lists what is actually bound rather than a hardcoded table, so it
---cannot describe keys the user has moved.

local notify = require("recommender.util.notify").create("[recommender]")
local rendering = require("recommender.float.rendering")
local kit = require("ui.kit")

local M = {}

local api = vim.api
local schedule = vim.schedule

-- ── helpers ────────────────────────────────────────────────────────────────

---@internal
---A value as one double-quoted `:Replace` argument. The command API joins
---`args` with plain spaces and :Replace tokenizes that string again, so a chain
---with a space (`foo(a, b)`) would otherwise arrive as several positionals.
---Inside the quotes only `\` and `"` are escaped; the tokenizer undoes exactly
---that, which also keeps `request.old` equal to the raw chain.
---@param s string
---@return string
local function replace_arg(s)
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

---@internal
---Returns true only for normal, modifiable, non-special windows.
---@param winid integer
---@return boolean
local function is_normal_window(winid)
  if not api.nvim_win_is_valid(winid) then
    return false
  end
  local bufnr = api.nvim_win_get_buf(winid)
  if not api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if vim.bo[bufnr].buftype ~= "" then
    return false
  end
  if not vim.bo[bufnr].modifiable then
    return false
  end
  return true
end

---@internal
---Find the best window to insert the alias into.
---Priority: stored source_win → alternate window → first normal window.
---@return integer|nil
local function find_target_window()
  if rendering.source_win and is_normal_window(rendering.source_win) then
    return rendering.source_win
  end
  local alt = vim.fn.win_getid(vim.fn.winnr("#"))
  if alt and alt ~= 0 and is_normal_window(alt) then
    return alt
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    if is_normal_window(win) then
      return win
    end
  end
  return nil
end

---The current window when an alias can go into it, else nil: `source_win` of a state.
---@return integer|nil
function M.normal_window()
  local win = api.nvim_get_current_win()
  return is_normal_window(win) and win or nil
end

---@internal
---A window that shows the buffer the suggestions were asked for: the one it was
---asked in, else another one. Asked from a window no alias can go into (a help
---page, a terminal), it is the nearest one that takes it.
---@param state table
---@return integer|nil win
local function window_of(state)
  if not state.source_win then
    return find_target_window()
  end
  local wins = vim.fn.win_findbuf(state.source_bufnr)
  if vim.tbl_contains(wins, state.source_win) then
    return state.source_win
  end
  return wins[1]
end

---@internal
---Insert `aliases` above the cursor line of the window they were asked in; the
---focus stays. Without a window it is the line the cursor was in last.
---@param state table
---@param aliases string[]
---@return boolean inserted
local function insert(state, aliases)
  local win = window_of(state)
  local why_not
  if win then
    -- `nvim_put` in the window itself: its cursor goes along
    local ok = pcall(api.nvim_win_call, win, function()
      api.nvim_put(aliases, "l", false, true)
    end)
    why_not = not ok and "the buffer is not modifiable" or nil
  elseif not state.source_win then
    why_not = "no suitable window for insertion"
  elseif not api.nvim_buf_is_loaded(state.source_bufnr) then
    why_not = "the buffer the aliases were asked for was closed"
  else
    local row = api.nvim_buf_get_mark(state.source_bufnr, '"')[1]
    local lines = vim.split(table.concat(aliases, "\n"), "\n", { plain = true })
    local at = math.max(row, 1) - 1
    if not pcall(api.nvim_buf_set_lines, state.source_bufnr, at, at, false, lines) then
      why_not = "the buffer is not modifiable"
    end
  end
  if why_not then
    notify.warn(("%s, nothing inserted: %s"):format(why_not, table.concat(aliases, "; ")))
    return false
  end
  return true
end

---@internal
---The suggestion at the picker's current cursor position, or nil.
---@return {chain:string, count:integer, alias:string}|nil
local function current_suggestion()
  local item = kit.chooser.current_item()
  return item and item.suggestion
end

---@internal
---The alias name of an assignment suggestion and the text that replaces the
---chain. The treesitter analyzer declares a shared prefix (`local api =
---vim.api` for `vim.api.nvim_x`); replacing the chain with the bare name would
---drop the members behind the prefix, so they stay (`api.nvim_x`).
---@param item Recommender.Suggestion
---@return string|nil var_name  nil when the suggestion is no assignment
---@return string|nil replacement
local function replacement_for(item)
  local var_name, target = item.alias:match("^%s*local%s+([%w_]+)%s*=%s*(.-)%s*$")
  if not var_name then
    var_name, target = item.alias:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
  end
  if not var_name then
    return nil
  end
  if item.chain:sub(1, #target + 1) == target .. "." then
    return var_name, var_name .. item.chain:sub(#target + 1)
  end
  return var_name, var_name
end

-- ── public ─────────────────────────────────────────────────────────────────

---Build the <CR> handler passed to `rendering.open()`: inserts (or, in
---replace mode, dispatches :Replace for) the chosen suggestion's alias.
---@param state table  Recommender state table (visible, ignored, replace_mode, …)
---@return fun(item: Recommender.Suggestion)
function M.make_on_select(state)
  return function(item)
    schedule(function()
      vim.cmd("normal! \27") -- ensure Normal mode
      vim.cmd("redraw")

      if state.replace_mode then
        local var_name, replacement = replacement_for(item)

        if var_name and vim.fn.exists(":Replace") == 2 then
          local target_win = window_of(state)
          if not target_win then
            notify.warn(("no window shows the buffer the aliases were asked for, nothing replaced: %s"):format(item.alias))
            return
          end
          -- :Replace works on the current buffer, and asks about it
          api.nvim_set_current_win(target_win)

          -- The one-shot WinClosed watcher is armed only here, on the branch
          -- that actually dispatches :Replace (ERR-30) -- arming it
          -- unconditionally left it staged against a snapshot the fallback
          -- branch below had already invalidated by inserting the alias
          -- itself, so an unrelated Telescope picker closing later would
          -- have reinserted that same alias a second time.
          local buf = api.nvim_win_get_buf(target_win)
          local snapshot = api.nvim_buf_get_lines(buf, 0, -1, false)
          require("recommender.float.autocmds").register_replace_finish(target_win, snapshot, item.alias, { old = item.chain })

          -- List form, not a formatted string (SEC-35): `item.chain` is raw
          -- buffer text -- the treesitter analyzer can hand back a chain
          -- spanning multiple lines -- and a `vim.cmd(string)` splits an
          -- embedded newline into separate Ex commands, each parsed and run
          -- on its own. `args` reaches :Replace as already-split values
          -- instead, with no command-line parsing involved.
          vim.cmd({ cmd = "Replace", args = { replace_arg(item.chain), replacement, "%" } })
        else
          insert(state, { item.alias })
        end
      else
        insert(state, { item.alias })
      end
    end)
  end
end

---Attach the extra buffer-local keymaps chooser doesn't provide: y (yank
---without closing), A (insert all), <BS>/U (ignore/un-ignore + refresh in
---place), ? (help).
---@param bufnr integer
---@param state table  Recommender state table (visible, ignored, replace_mode, ...)
---@param user table|boolean|nil  `config.float_keymaps`
---@return Lib.Keymap.Registered[]|nil
function M.attach_extra(bufnr, state, user)
  if not bufnr or not api.nvim_buf_is_valid(bufnr) then
    return
  end

  ---@internal
  ---Re-run the analysis in the source buffer, keeping the cursor where it is.
  ---@return nil
  local function refresh_in_place()
    state._restore_index = kit.chooser.current_index()
    local source_bufnr = state.source_bufnr
    schedule(function()
      if not (source_bufnr and api.nvim_buf_is_valid(source_bufnr)) then
        notify.warn("Source buffer no longer valid")
        rendering.close()
        return
      end
      api.nvim_buf_call(source_bufnr, state.refresh)
    end)
  end

  ---@type Lib.Keymap.Registered[]
  local bound

  ---@type Lib.Keymap.Spec
  local spec = {
    order = { "yank", "insert_all", "ignore", "unignore", "help" },
    actions = {
      -- Yank selected alias to system clipboard without inserting or closing
      yank = {
        default = "y",
        desc = "yank alias to clipboard",
        rhs = function()
          local item = current_suggestion()
          if not item then
            return
          end
          vim.fn.setreg("+", item.alias)
          vim.fn.setreg("*", item.alias)
          notify.info("Yanked: " .. item.alias)
        end,
      },

      -- Insert ALL visible aliases at once into source buffer
      insert_all = {
        default = "A",
        desc = "insert ALL visible aliases",
        rhs = function()
          if #state.visible == 0 then
            return
          end

          -- Several chains may share one declaration (a treesitter prefix
          -- alias); each line is inserted once.
          local all_aliases, seen = {}, {}
          for _, item in ipairs(state.visible) do
            if not seen[item.alias] then
              seen[item.alias] = true
              all_aliases[#all_aliases + 1] = item.alias
            end
          end

          rendering.close()

          schedule(function()
            if insert(state, all_aliases) then
              notify.info(("Inserted %d alias(es)"):format(#all_aliases))
            end
          end)
        end,
      },

      -- Ignore current entry for this buffer session
      ignore = {
        default = "<BS>",
        desc = "ignore entry (this session)",
        rhs = function()
          local item = current_suggestion()
          if not item then
            return
          end
          state.ignored[item.chain] = true
          refresh_in_place()
        end,
      },

      -- Un-ignore all -> refresh
      unignore = {
        default = "U",
        desc = "un-ignore all",
        rhs = function()
          for k in pairs(state.ignored) do
            state.ignored[k] = nil
          end
          refresh_in_place()
        end,
      },

      -- Inline help, built from what is actually bound: a hardcoded list
      -- would start lying the moment somebody moved one of these keys.
      help = {
        default = "?",
        desc = "this help",
        rhs = function()
          local lines = { "Recommender keymaps:", "" }
          -- The navigation keys belong to kit's chooser, not to this module,
          -- so they are named rather than read back.
          for _, l in ipairs({
            "  j / k, arrows   Navigate entries",
            "  Enter           Insert selected alias",
          }) do
            lines[#lines + 1] = l
          end
          for _, entry in ipairs(bound or {}) do
            if entry.lhs and entry.bound then
              lines[#lines + 1] = ("  %-15s %s"):format(entry.lhs, entry.desc or entry.name)
            end
          end
          lines[#lines + 1] = "  q / Esc         Close"
          notify.info(table.concat(lines, "\n"))
        end,
      },
    },
  }

  ---@type table|false|nil
  local overrides = nil
  if type(user) == "table" or user == false then
    overrides = user
  end

  bound = require("lib.nvim.bindings.keymap").register("Recommender", spec, overrides, {
    buffer = bufnr,
    surface = "float",
  })
  return bound
end

--- The pure window-selection helpers behind `make_on_select()`/
--- `attach_extra()`'s insert-target logic -- neither touches `kit` -- exposed
--- for `TESTS/float_keymaps_spec.lua`. Not part of the public API -- stay
--- local to this module for callers and may change shape without notice.
M._internal = {
  is_normal_window = is_normal_window,
  find_target_window = find_target_window,
  replace_arg = replace_arg,
}

return M
