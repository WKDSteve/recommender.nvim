-- TESTS/pty_replace_alias_spec.lua -- replace mode in the REAL fzf-lua window (tier 2.5).
-- @timeout case=280000 file=300000
--
-- A real Neovim runs inside tmux (WSL on Windows, testing.nvim's `testing.pty`) with recommender.nvim,
-- replacer.nvim on its fzf engine, pickers.nvim and fzf-lua; the screen of the terminal is read back. The
-- three edges of task recommender.nvim/replace-modus-session-ende-ueber-oeffentliches-replacer-sign that a
-- headless editor cannot reach (fzf shows 0/0 entries there), each in its own terminal editor
-- (TESTS/pty/init.lua, case from REC_PTY_CASE):
--   split   fzf-lua `winopts.split = "enew"` reuses the window of the file (no WinClosed): <C-a>, yes ->
--           the declaration is inserted once and the watcher is gone
--   filter  the <C-f> filter of pickers.refine opens between two pickers: the second picker lists the one
--           match left, <C-a>, yes -> only that match is replaced, the declaration is inserted
--   tmux    fzf-tmux in a tmux pane below (no Neovim window at all): <C-a>, yes -> declaration inserted;
--           <Esc> -> replacer still reports the end (cancelled), nothing inserted, the watcher is gone
-- Skipped (a reported n/a, never green) without tmux, fzf or fzf-tmux on the host of tmux, a checkout of
-- fzf-lua, pickers.nvim, replacer.nvim, lib.nvim or ui.nvim on this machine, or testing.nvim on the runtimepath.

---@param H table harness
return function(H)
  local ESC = string.char(27)
  local BS = string.char(92)

  local ok_pty, pty = pcall(require, "testing.pty")
  if not ok_pty then
    print("n/a  testing.nvim is not on the runtimepath (testing.pty)")
    return
  end
  local available, reason = pty.available()
  if not available then
    print("n/a  " .. reason)
    return
  end

  ---Windows path -> the path WSL sees (`E:\x` -> `/mnt/e/x`); Linux paths stay.
  ---@param path string
  ---@return string
  local function host_path(path)
    path = path:gsub(BS, "/")
    local drive, rest = path:match("^(%a):(.*)$")
    if not drive then
      return path
    end
    return "/mnt/" .. drive:lower() .. rest
  end

  local this = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
  local root = vim.fs.dirname(vim.fs.dirname(this))

  ---A plugin checkout: the runtimepath of this editor, then the usual places.
  ---@param name string
  ---@param module string
  ---@return string|nil
  local function checkout(name, module)
    local rel = "lua/" .. module:gsub("%.", "/")
    local found = vim.api.nvim_get_runtime_file(rel .. "/init.lua", false)[1]
      or vim.api.nvim_get_runtime_file(rel .. ".lua", false)[1]
    if found then
      return (vim.fn.fnamemodify(found, ":p"):gsub(BS, "/"):match("^(.*)/lua/"))
    end
    local places = {
      vim.fs.dirname(root) .. "/" .. name,
      root .. "/.deps/" .. name,
      (vim.uv.os_getenv("LOCALAPPDATA") or "") .. "/nvim-data/lazy/" .. name,
      (vim.uv.os_getenv("HOME") or "") .. "/.local/share/nvim/lazy/" .. name,
    }
    for _, p in ipairs(places) do
      if vim.fn.isdirectory(p .. "/lua") == 1 then
        return (p:gsub(BS, "/"))
      end
    end
    return nil
  end

  local rtp = {}
  for _, dep in ipairs({
    { "lib.nvim", "lib.nvim" },
    { "ui.nvim", "ui" },
    { "replacer.nvim", "replacer" },
    { "pickers.nvim", "pickers" },
    { "fzf-lua", "fzf-lua" },
  }) do
    local dir = checkout(dep[1], dep[2])
    if not dir then
      print("n/a  " .. dep[1] .. " is not installed on this machine")
      return
    end
    rtp[#rtp + 1] = host_path(dir)
  end

  -- fzf and fzf-tmux on the host of tmux
  local argv = { "sh", "-c", "command -v fzf && command -v fzf-tmux" }
  if require("testing.platform").is_windows() then
    argv = { "wsl" }
    local distro = vim.uv.os_getenv("TESTING_WSL_DISTRO")
    if distro and distro ~= "" then
      vim.list_extend(argv, { "-d", distro })
    end
    vim.list_extend(argv, { "--exec", "sh", "-c", "command -v fzf && command -v fzf-tmux" })
  end
  if vim.system(argv, { text = true }):wait(15000).code ~= 0 then
    print("n/a  fzf or fzf-tmux is not installed on the host of tmux")
    return
  end

  ---The screen without colour sequences, which split words.
  ---@param s table session
  ---@return string
  local function plain(s)
    return (s:screen():gsub(ESC .. "%[[%d;:]*m", ""))
  end

  ---@param s table session
  ---@param needle string
  ---@param ms integer
  ---@return boolean
  local function waits(s, needle, ms)
    local deadline = vim.uv.hrtime() + ms * 1e6
    repeat
      if plain(s):find(needle, 1, true) then
        return true
      end
      vim.wait(100)
    until vim.uv.hrtime() > deadline
    return false
  end

  ---Until the screen shows `needle` and has not changed for 300 ms. For a key that goes to fzf: a key of `--expect`
  ---(<C-a>, <C-f>, <Esc>) that arrives while fzf 0.44 still draws can stop it for good, the key takes the lock of the
  ---terminal and wants that of the render queue, the drawing the other way round (a SIGQUIT of the hanging fzf shows
  ---both). No person types that early, this spec did.
  ---@param s table session
  ---@param needle string
  ---@param ms integer
  ---@return boolean
  local function rests(s, needle, ms)
    local deadline = vim.uv.hrtime() + ms * 1e6
    local last, since = nil, 0
    repeat
      local now, shown = vim.uv.hrtime(), plain(s)
      if shown ~= last then
        last, since = shown, now
      elseif shown:find(needle, 1, true) and now - since >= 300 * 1e6 then
        return true
      end
      vim.wait(50)
    until vim.uv.hrtime() > deadline
    return false
  end

  ---Run one terminal editor through `steps`: `{ send = {...} }` types keys, `{ see = text, what = ... }`
  ---waits for text on the screen, `{ rests = text, what = ... }` until it also stands still, `{ gone = text,
  ---what = ... }` checks it is not there, `{ top = text }` that the screen starts with it. The first failed check
  ---ends the case with the screen in the message.
  ---@param case string REC_PTY_CASE
  ---@param steps table[]
  local function run(case, steps)
    local session, err = pty.open({
      "env",
      "REC_PTY_ROOT=" .. host_path(root),
      "REC_PTY_RTP=" .. table.concat(rtp, ","),
      "REC_PTY_CASE=" .. case,
      "nvim",
      "--clean",
      "-c",
      "luafile " .. host_path(root) .. "/TESTS/pty/init.lua",
    }, { cols = 120, rows = 32 })
    H.ok(session ~= nil, case .. ": the session starts: " .. tostring(err))
    if not session then
      return
    end
    local all = { { see = "PTY-READY " .. case, what = "the terminal editor got ready", ms = 60000 } }
    vim.list_extend(all, steps)
    for _, step in ipairs(all) do
      local good, what = true, nil
      if step.send then
        session:send(step.send)
      elseif step.see then
        good, what = waits(session, step.see, step.ms or 20000), step.what
      elseif step.rests then
        good, what = rests(session, step.rests, step.ms or 20000), step.what
      elseif step.gone then
        good, what = not plain(session):find(step.gone, 1, true), step.what
      elseif step.top then
        good, what = plain(session):sub(1, #step.top) == step.top, step.what
      end
      if not good then
        local shown = plain(session)
        session:close()
        H.ok(false, case .. ": " .. what .. ":\n" .. shown)
        return
      end
    end
    session:close()
    H.ok(true, case .. ": all steps")
  end

  -- the float of replace mode, then <CR> on the only suggestion starts :Replace in the picker
  local open_picker = {
    { send = { ":Recommender -r", "Enter" } },
    { see = "[REPLACE MODE]", what = "the float opened in replace mode" },
    { see = "alpha.one (6 hits)", what = "it suggests alpha.one" },
    { send = { "Enter" } },
    { see = "Select matches>", what = "the replacer picker opened" },
    { rests = "6/6", what = "its list is loaded and drawn" },
  }
  ---@param n integer
  local function apply_all(n)
    return {
      { send = { "C-a" } },
      -- at rest: the pane of fzf-tmux is gone and the editor has its full height again
      { rests = ("Apply ALL %d spot(s)"):format(n), what = "<C-a> asks before applying all" },
      { send = { "y" } },
      { rests = "local one = alpha.one", what = "the declaration was inserted" },
      -- not the message itself: a redraw (the editor growing back) may have wiped it off the command line
      { send = { ":RecPtyNotes", "Enter" } },
      { see = ("%d spot(s) in 1 file(s)"):format(n), what = "the matches were replaced" },
    }
  end
  local settled = {
    { send = { ":RecPtyDone", "Enter" } },
    { see = "DONE: [applied/true]", what = "replacer reported one applied run" },
    { send = { ":RecPtyArmed", "Enter" } },
    { see = "ARMED: false", what = "the watcher of recommender is gone" },
  }

  local split = vim.list_extend({}, open_picker)
  vim.list_extend(split, {
    { see = "t.lua:6:12: local v6 = alpha.one(6)", what = "the picker lists all six matches" },
    { top = "Select matches>", what = "the picker took the window of the file (first screen line)" },
  })
  vim.list_extend(split, apply_all(6))
  vim.list_extend(split, {
    { see = "local v6 = one(6)", what = "every use reads the alias" },
  })
  vim.list_extend(split, settled)
  run("split", split)

  local filter = vim.list_extend({}, open_picker)
  vim.list_extend(filter, {
    { send = { "C-f" } },
    { see = "Refine results", what = "<C-f> opened the filter prompt of pickers.refine" },
    { see = "1: content contains", what = "the first choice is content contains" },
    { send = { "1", "Enter" } },
    { see = "content contains (/", what = "it asks for the term" },
    { send = { "(2)", "Enter" } },
    { see = "content~(2) (1/6)", what = "the second picker shows the filter and one of six" },
    { rests = "t.lua:2:12: local v2 = alpha.one(2)", what = "it lists the one match left" },
  })
  vim.list_extend(filter, apply_all(1))
  vim.list_extend(filter, {
    { see = "local v2 = one(2)", what = "the filtered match reads the alias" },
    { see = "local v3 = alpha.one(3)", what = "the others are untouched" },
  })
  vim.list_extend(filter, settled)
  run("filter", filter)

  local tmux = vim.list_extend({}, open_picker)
  vim.list_extend(tmux, apply_all(6))
  vim.list_extend(tmux, {
    { see = "local v6 = one(6)", what = "every use reads the alias" },
  })
  vim.list_extend(tmux, settled)
  run("tmux", tmux)

  local cancel = vim.list_extend({}, open_picker)
  vim.list_extend(cancel, {
    { send = { "Escape" } },
    -- the ruler: the list shows the lines of the file too
    { rests = "1,1  ", what = "the tmux pane closed, the file is back" },
    { send = { ":RecPtyDone", "Enter" } },
    { see = "DONE: [cancelled/false]", what = "replacer reported the cancelled run" },
    { send = { ":RecPtyArmed", "Enter" } },
    { see = "ARMED: false", what = "the watcher of recommender is gone" },
    { gone = "local one = alpha.one", what = "nothing was inserted" },
  })
  run("tmux", cancel)
end
