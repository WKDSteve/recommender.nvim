-- Live check through a real terminal (engine "pty" of testing.nvim): replace mode with the REAL replacer.nvim on its
-- fzf engine and the real fzf (the fzf half of section 6 of ALL/manual-test-checklists/recommender.md). `:Recommender -r`,
-- <CR> on the chain, then in fzf-lua's terminal:
--   * a query narrows the list to one match, <CR> applies it: the declaration is inserted
--   * <Esc> cancels: the buffer stays as it was, the watcher is gone
--   * <C-a>, "y" replaces all six matches and inserts the declaration
--   * <C-a>, "n" replaces nothing and inserts nothing
-- rec-replace-telescope-live is the telescope half (through the child's RPC). A headless fzf lists nothing, so this
-- sheet reads fzf's screen through a real terminal. Needs the fzf and rg programs and checkouts of replacer.nvim and
-- fzf-lua: without them a skip, so no `feature` (a machine without fzf must not count against
-- the catalog).
local DECL_ANY = [[vim.tbl_contains(vim.api.nvim_buf_get_lines(_G.source, 0, -1, false), "local one = alpha.one")]]
-- how many lines still call alpha.one, and how many call the alias
local LEFT = [[#vim.tbl_filter(function(l) return l:find("= alpha.one(", 1, true) ~= nil end,
  vim.api.nvim_buf_get_lines(_G.source, 0, -1, false))]]
local ALIASED = [[#vim.tbl_filter(function(l) return l:find("= one(", 1, true) ~= nil end,
  vim.api.nvim_buf_get_lines(_G.source, 0, -1, false))]]
local NO_FZF = [[(function()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype == "terminal" and vim.bo[buf].filetype == "fzf" then return false end
  end
  return true
end)()]]

-- For every step that waits for fzf: on a machine at full load it was seen to get no time for half a minute.
local SLOW = 60000

-- fzf draws its prompt before it has read a line, and a key pressed then closes it with nothing selected: only its
-- counter ("6/6 (0)": all of them listed, none marked) says that it is ready for one.
local function listed(n, note)
  return { see = ("%d/%d ("):format(n, n), timeout = SLOW, note = note }
end

local function start(note)
  return {
    {
      lua = [[vim.cmd("silent! only")
      _G.open("t.lua", _G.sample())
      _G.source = vim.api.nvim_get_current_buf()
      _G.before = _G.text()]],
    },
    { keys = ":Recommender -r<CR>", note = note },
    { wait = "_G.open_float()", timeout = 5000 },
    { keys = "<CR>", timeout = SLOW, note = "the alpha.one chain" },
    { see = "Select matches>", timeout = SLOW, note = "replacer's fzf picker opens in a terminal" },
    listed(6, "rg's matches are listed"),
  }
end

local function no_watcher(note)
  return {
    wait = [[not pcall(vim.api.nvim_get_autocmds, { group = "RecommenderNvimReplaceInsert" })]],
    timeout = 5000,
    note = note or "the watcher is gone",
  }
end

local parts = {
  {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      assert(_G.add_live("replacer.nvim", "fzf-lua"))
      vim.cmd.runtime("plugin/replacer.lua") -- :Replace is registered there, not in setup()
      -- fzf-lua hands the editor's server to fzf's helper; on POSIX a pty child may only have one by a short name
      -- (testing.nvim docs/SHEETS.md, Pty sheets)
      if vim.fn.has("win32") == 0 then
        vim.g.fzf_lua_server = vim.fn.serverstart("/tmp/rec-pty-fzf-" .. vim.fn.getpid())
      end
      require("replacer").setup({ engine = "fzf", confirm_all = true, write_changes = false })
      require("recommender").setup({})
      _G.sandbox()]],
      note = "replacer.nvim on fzf, confirm_all on",
    },
  },

  -- a query, <CR>: one match, then the declaration
  start("confirmed replace"),
  {
    { keys = "v3" },
    { see = "1/6", timeout = SLOW, note = "the query leaves one match" },
    { keys = "<CR>", timeout = SLOW },
    { wait = DECL_ANY, timeout = SLOW, note = "the declaration after the replace" },
    { expect = ALIASED .. " == 1 and " .. LEFT .. " == 5", note = "one match replaced" },
    { wait = NO_FZF, note = "fzf is gone" },
    no_watcher(),
  },

  -- <Esc>: nothing (the first <Esc> leaves fzf-lua's terminal mode, the second aborts fzf)
  start("cancelled replace"),
  {
    { keys = "<Esc>", timeout = SLOW },
    { keys = "<Esc>", timeout = SLOW },
    { wait = NO_FZF, timeout = SLOW, note = "fzf closes" },
    no_watcher(),
    { expect = [[_G.eq(_G.text(_G.source), _G.before)]], note = "the buffer as it was, no declaration" },
  },

  -- <C-a>, yes
  start("apply all, yes"),
  {
    { keys = "<C-a>", timeout = SLOW },
    { see = "Apply ALL 6 spot(s)", timeout = SLOW, note = "<C-a> asks before applying all" },
    { lua = "vim.wait(700)", note = "the question takes hotkeys after 500 ms" },
    { keys = "y", timeout = SLOW },
    { wait = DECL_ANY, timeout = SLOW, note = "the declaration after the replace" },
    { expect = ALIASED .. " == 6 and " .. LEFT .. " == 0", note = "all six replaced" },
    no_watcher(),
  },

  -- <C-a>, no
  start("apply all, no"),
  {
    { keys = "<C-a>", timeout = SLOW },
    { see = "Apply ALL 6 spot(s)", timeout = SLOW, note = "<C-a> asks before applying all" },
    { lua = "vim.wait(700)" },
    { keys = "n", timeout = SLOW },
    no_watcher(),
    { lua = "vim.wait(100)" },
    { expect = [[_G.eq(_G.text(_G.source), _G.before)]], note = "nothing replaced, nothing inserted" },
  },
}

-- <C-r> six times: every press replaces the match under the cursor and reopens the picker
parts[#parts + 1] = start("replace and reopen")
local reopen = {}
for i = 1, 6 do
  if i > 1 then
    reopen[#reopen + 1] = listed(7 - i, ("picker %d lists the matches that are left"):format(i))
  end
  reopen[#reopen + 1] = { expect = "not (" .. DECL_ANY .. ")", note = ("no declaration while picker %d is open"):format(i) }
  reopen[#reopen + 1] = { keys = "<C-r>", timeout = SLOW }
  reopen[#reopen + 1] = {
    wait = ALIASED .. (" == %d"):format(i),
    timeout = SLOW,
    note = ("<C-r> %d replaced its match"):format(i),
  }
end
reopen[#reopen + 1] = { wait = DECL_ANY, timeout = SLOW, note = "the declaration once the last picker closed" }
reopen[#reopen + 1] = { expect = LEFT .. " == 0", note = "no match skipped" }
reopen[#reopen + 1] = { wait = NO_FZF, timeout = SLOW, note = "fzf is gone" }
reopen[#reopen + 1] = no_watcher()
parts[#parts + 1] = reopen

local steps = {}
for i_part = 1, #parts do
  local part = parts[i_part]
  for i_step = 1, #part do
    steps[#steps + 1] = part[i_step]
  end
end

return {
  id = "rec.replace-fzf-pty",
  title = "recommender.nvim: replace mode with the real replacer.nvim in fzf's terminal: confirm, cancel, <C-a> yes/no, <C-r>",
  task = "recommender.nvim/pty-blatt-replace-ueber-fzf-lua-im-echten-terminal",
  engine = "pty",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the fzf program is not on PATH" },
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not on PATH (replacer.nvim searches with it)" },
    {
      lua = [[(function()
        dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        local rtp = vim.o.runtimepath
        local ok = _G.add_live("replacer.nvim", "fzf-lua")
        vim.o.runtimepath = rtp
        return ok
      end)()]],
      reason = "replacer.nvim or fzf-lua is not installed here",
    },
  },
  steps = steps,
}
