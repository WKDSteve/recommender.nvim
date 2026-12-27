-- TESTS/float_done_signal_spec.lua — recommender.float.autocmds, signal path:
-- the replace-mode alias is inserted when replacer.nvim reports `User
-- ReplacerDone` for the run that was started for it (no picker windows, no
-- tick heuristics). replacer.nvim itself is not a dependency: the event is
-- fired by hand, as replacer would.

return function(H)
  local fa = require("recommender.float.autocmds")
  local api = vim.api
  local GROUP = "RecommenderNvimReplaceInsert"

  local created = {} ---@type integer[]
  ---@param lines string[]
  ---@return integer win, integer buf
  local function target(lines)
    local buf = api.nvim_create_buf(false, true)
    created[#created + 1] = buf
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    local win = api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
    return win, buf
  end

  local function armed()
    return pcall(api.nvim_get_autocmds, { group = GROUP }) and #api.nvim_get_autocmds({ group = GROUP }) > 0
  end

  ---@param data table
  local function fire(data)
    api.nvim_exec_autocmds("User", { pattern = "ReplacerDone", modeline = false, data = data })
  end

  local function lines_of(buf)
    return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "|")
  end

  -- An applied run of our own :Replace inserts the alias once ----------------
  do
    local win, buf = target({ "a", "b" })
    fa.register_replace_finish(win, {}, "local x = vim.x", { signal = true, old = "vim.x" })
    H.ok(armed(), "signal: the watcher is armed")
    fire({ reason = "applied", applied = true, files = 1, spots = 2, old = "vim.x", new = "x" })
    H.eq(lines_of(buf), "local x = vim.x|a|b", "signal: an applied run inserts the alias")
    H.falsy(armed(), "signal: the watcher is removed after the insert")
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "vim.x", new = "x" })
    H.eq(lines_of(buf), "local x = vim.x|a|b", "signal: a later event inserts nothing more")
  end

  -- A cancelled or empty run inserts nothing and disarms --------------------
  for _, reason in ipairs({ "cancelled", "no_matches", "no_picker", "error" }) do
    local win, buf = target({ "a" })
    fa.register_replace_finish(win, {}, "ALIAS", { signal = true, old = "q" })
    fire({ reason = reason, applied = false, files = 0, spots = 0, old = "q", new = "z" })
    H.eq(lines_of(buf), "a", "signal: " .. reason .. " inserts nothing")
    H.falsy(armed(), "signal: " .. reason .. " removes the watcher")
  end

  -- An event of an unrelated :Replace is ignored ------------------------------
  do
    local win, buf = target({ "a" })
    fa.register_replace_finish(win, {}, "ALIAS", { signal = true, old = "mine" })
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "other", new = "z" })
    H.eq(lines_of(buf), "a", "signal: another run's event does not insert")
    H.ok(armed(), "signal: and the watcher keeps waiting for its own run")
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "mine", new = "z" })
    H.eq(lines_of(buf), "ALIAS|a", "signal: its own run's event inserts")
  end

  -- Re-arming supersedes the previous watcher ---------------------------------
  do
    local win, buf = target({ "a" })
    fa.register_replace_finish(win, {}, "OLD", { signal = true, old = "q" })
    fa.register_replace_finish(win, {}, "NEW", { signal = true, old = "q" })
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "q", new = "z" })
    H.eq(lines_of(buf), "NEW|a", "signal: only the newest watcher inserts")
  end

  -- Target window gone: nothing raised, nothing inserted ----------------------
  do
    vim.cmd("silent! only")
    local buf = api.nvim_create_buf(false, true)
    created[#created + 1] = buf
    local win = api.nvim_open_win(buf, false, { relative = "editor", row = 0, col = 0, width = 5, height = 1 })
    fa.register_replace_finish(win, {}, "ALIAS", { signal = true, old = "q" })
    api.nvim_win_close(win, true)
    local ok = pcall(fire, { reason = "applied", applied = true, files = 1, spots = 1, old = "q", new = "z" })
    H.ok(ok, "signal: a vanished target window does not raise")
    H.falsy(armed(), "signal: and the watcher is removed")
  end

  -- Without replacer.nvim's event the heuristic path is used -------------------
  do
    H.eq(fa.done_event(), nil, "no replacer.nvim on the path: no signal")
    local win, buf = target({ "a" })
    fa.register_replace_finish(win, { "a" }, "ALIAS", { start_timeout_ms = 20, on_unrecognised = function() end })
    H.ok(armed(), "fallback: the heuristic watcher is armed")
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "q", new = "z" })
    H.eq(lines_of(buf), "a", "fallback: the event is ignored by the heuristic watcher")
    vim.wait(80, function()
      return false
    end, 5)
    H.falsy(armed(), "fallback: the start timeout disarmed it")
  end

  -- Apply-all (and <C-r> to the last match) leave the cursor elsewhere: the declaration still goes above the
  -- cursor line of before :Replace, never under the first use ---------------------------------------------------
  do
    local before = {}
    for n = 1, 6 do
      before[n] = ("local v%d = alpha.one(%d)"):format(n, n)
    end
    local win, buf = target(before)
    api.nvim_win_set_cursor(win, { 1, 0 })
    fa.register_replace_finish(win, vim.deepcopy(before), "local one = alpha.one", { signal = true, old = "alpha.one" })
    for n = 1, 6 do
      api.nvim_buf_set_lines(buf, n - 1, n, false, { ("local v%d = one(%d)"):format(n, n) })
    end
    api.nvim_win_set_cursor(win, { 3, 4 }) -- where replacer's apply-all left it
    fire({ reason = "applied", applied = true, files = 1, spots = 6, old = "alpha.one", new = "one" })
    local got = api.nvim_buf_get_lines(buf, 0, 2, false)
    H.eq(got[1], "local one = alpha.one", "signal: the declaration is line 1, above every use")
    H.eq(got[2], "local v1 = one(1)", "signal: the first use follows it")
    H.eq(api.nvim_win_get_cursor(win)[1], 1, "signal: the cursor is on the declaration")
  end

  -- The cursor of before :Replace stood below the first use: the declaration goes above the first changed line ---
  do
    local before = { "local a = vim.fn.x()", "-- gap", "local b = vim.fn.y()" }
    local win, buf = target(before)
    api.nvim_win_set_cursor(win, { 3, 0 })
    fa.register_replace_finish(win, vim.deepcopy(before), "local fn = vim.fn", { signal = true, old = "vim.fn" })
    api.nvim_buf_set_lines(buf, 0, 1, false, { "local a = fn.x()" })
    api.nvim_buf_set_lines(buf, 2, 3, false, { "local b = fn.y()" })
    fire({ reason = "applied", applied = true, files = 1, spots = 2, old = "vim.fn", new = "fn" })
    H.eq(
      lines_of(buf),
      "local fn = vim.fn|local a = fn.x()|-- gap|local b = fn.y()",
      "signal: above the first replaced use, not at the cursor line below it"
    )
  end

  -- The first changed line stands in the middle of a multi-line construct: the declaration goes above it ---
  do
    ---@param before string[]
    ---@param changed integer  1-based line :Replace rewrites
    ---@param replacement string
    ---@param filetype? string
    ---@return string
    local function run(before, changed, replacement, filetype)
      local win, buf = target(before)
      vim.bo[buf].filetype = filetype or "lua"
      api.nvim_win_set_cursor(win, { #before, 0 })
      fa.register_replace_finish(win, vim.deepcopy(before), "local fn = vim.fn", { signal = true, old = "vim.fn" })
      api.nvim_buf_set_lines(buf, changed - 1, changed, false, { replacement })
      fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "vim.fn", new = "fn" })
      return lines_of(buf)
    end

    H.eq(
      run({ "local a = 1", "local t = {", "  vim.fn.x(),", "}" }, 3, "  fn.x(),"),
      "local a = 1|local fn = vim.fn|local t = {|  fn.x(),|}",
      "signal: above the table constructor, not inside it"
    )
    H.eq(
      run({ "foo(a,", "  b,", "  vim.fn.x())" }, 3, "  fn.x())"),
      "local fn = vim.fn|foo(a,|  b,|  fn.x())",
      "signal: above the call, not between its arguments"
    )
    H.eq(
      run({ "local function f()", "  local y = 2", "  return g({", "    vim.fn.x(y),", "  })", "end" }, 4, "    fn.x(y),"),
      "local function f()|  local y = 2|local fn = vim.fn|  return g({|    fn.x(y),|  })|end",
      "signal: above the statement, still inside the function"
    )
    H.eq(
      run({ "# t", "", "```lua", "vim.fn.x()", "```" }, 4, "fn.x()", "markdown"),
      "# t||```lua|local fn = vim.fn|fn.x()|```",
      "signal: a tree of another language moves nothing"
    )
  end

  -- The target window shows another buffer by the time the run ends: the alias stays with the replaced buffer -----
  do
    local win, buf = target({ "vim.x()" })
    local other = api.nvim_create_buf(false, true)
    created[#created + 1] = other
    api.nvim_buf_set_lines(other, 0, -1, false, { "unrelated" })

    fa.register_replace_finish(win, { "vim.x()" }, "local x = vim.x", { signal = true, old = "vim.x" })
    api.nvim_win_set_buf(win, other)
    fire({ reason = "applied", applied = true, files = 1, spots = 1, old = "vim.x", new = "x" })
    H.eq(lines_of(other), "unrelated", "signal: the buffer now in the window is not touched")
    H.eq(lines_of(buf), "local x = vim.x|vim.x()", "signal: the declaration goes into the replaced buffer")

    -- the heuristic path: nothing was replaced, so switching buffers is no change
    api.nvim_win_set_buf(win, buf)
    api.nvim_buf_set_lines(buf, 0, -1, false, { "vim.y()" })
    fa.register_replace_finish(win, { "vim.y()" }, "ALIAS", {
      signal = false,
      start_timeout_ms = 20,
      on_unrecognised = function() end,
    })
    api.nvim_win_set_buf(win, other)
    vim.wait(80, function()
      return false
    end, 5)
    H.eq(lines_of(other), "unrelated", "fallback: another buffer in the window does not count as a change")
    H.eq(lines_of(buf), "vim.y()", "fallback: and nothing was replaced, so nothing is declared")
  end

  for _, buf in ipairs(created) do
    pcall(api.nvim_buf_delete, buf, { force = true })
  end
end
