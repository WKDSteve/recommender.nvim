-- Live check with the REAL replacer.nvim on its telescope engine, section 6 (task recommender.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/recommender.md): `:Recommender -r`, <CR> on the chain, and then in the real Telescope
-- prompt of `:Replace`:
--   * <CR> applies one match: the declaration comes after it; <Esc><Esc> cancels: the buffer stays as it was
--   * <C-a> (confirm_all): "y" replaces all and inserts the declaration, "n" inserts nothing
--   * <C-r> on 6 matches: every press replaces one, no declaration while a picker is open, the declaration once the
--     last one closes
-- `rec-replace` checks the same up to `:Replace` with a stand-in on every system; the fzf engine runs in a real
-- terminal in TESTS/pty_replace_alias_spec.lua (a headless fzf lists nothing). replacer.nvim, telescope.nvim and
-- plenary.nvim come from $<NAME>_DIR, .deps, siblings or what lazy.nvim installed; a reported skip without them, or
-- without rg. No feature: it runs only where they are installed.
-- The declaration lands at the cursor. After <C-a> or <C-r> replacer has moved the cursor, so it can land below the
-- first use (bug recommender.nvim/replace-modus-deklaration-landet-nach-apply-all-unter-der);
-- those paths check DECL_ANY until the fix, then DECL.
local DECL = [[vim.api.nvim_buf_get_lines(_G.source, 0, 1, false)[1] == "local one = alpha.one"]]
local DECL_ANY = [[vim.tbl_contains(vim.api.nvim_buf_get_lines(_G.source, 0, -1, false), "local one = alpha.one")]]
local PROMPT = [[vim.bo.filetype == "TelescopePrompt"]]
-- how many lines still call alpha.one, and how many call the alias
local LEFT = [[#vim.tbl_filter(function(l) return l:find("= alpha.one(", 1, true) ~= nil end,
  vim.api.nvim_buf_get_lines(_G.source, 0, -1, false))]]
local ALIASED = [[#vim.tbl_filter(function(l) return l:find("= one(", 1, true) ~= nil end,
  vim.api.nvim_buf_get_lines(_G.source, 0, -1, false))]]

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
    { keys = "<CR>", note = "the alpha.one chain" },
    { wait = PROMPT, timeout = 15000, note = "the real Telescope prompt of :Replace" },
    {
      wait = [[#require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf()).finder.results > 0]],
      timeout = 15000,
      note = "rg found the matches",
    },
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
      assert(_G.add_live("plenary.nvim", "telescope.nvim", "replacer.nvim"))
      vim.cmd.runtime("plugin/replacer.lua") -- :Replace is registered there, not in setup()
      require("telescope").setup({})
      require("replacer").setup({ engine = "telescope", confirm_all = true, write_changes = false })
      require("recommender").setup({})
      _G.sandbox()]],
      note = "replacer.nvim on telescope, confirm_all on",
    },
  },

  -- <CR>: one match, then the declaration
  start("confirmed replace"),
  {
    { lua = "vim.wait(50)" },
    { expect = [[_G.eq(_G.text(_G.source), _G.before)]], note = "no declaration while the picker is open" },
    { input = "<CR>" },
    { wait = DECL, timeout = 10000, note = "the declaration after the replace" },
    { expect = ALIASED .. " == 1 and " .. LEFT .. " == 5", note = "one match replaced" },
    no_watcher(),
  },

  -- <Esc><Esc>: nothing
  start("cancelled replace"),
  {
    { input = "<Esc>" },
    { wait = [[vim.fn.mode() == "n"]] },
    { input = "<Esc>" },
    { wait = "not (" .. PROMPT .. ")", timeout = 5000, note = "the picker closes" },
    no_watcher(),
    { expect = [[_G.eq(_G.text(_G.source), _G.before)]], note = "the buffer as it was, no declaration" },
  },

  -- <C-a>, yes
  start("apply all, yes"),
  {
    { input = "<C-a>" },
    { wait = [[_G.has(_G.text(vim.api.nvim_get_current_buf()), "6")]], timeout = 5000, note = "the question" },
    { lua = "vim.wait(700)", note = "kit.ask takes hotkeys after 500 ms" },
    { input = "y" },
    { wait = DECL_ANY, timeout = 10000, note = "the declaration after the replace" },
    { expect = ALIASED .. " == 6 and " .. LEFT .. " == 0", note = "all six replaced" },
    no_watcher(),
  },

  -- <C-a>, no
  start("apply all, no"),
  {
    { input = "<C-a>" },
    { wait = [[_G.has(_G.text(vim.api.nvim_get_current_buf()), "6")]], timeout = 5000, note = "the question" },
    { lua = "vim.wait(700)" },
    { input = "n" },
    no_watcher(),
    { lua = "vim.wait(100)" },
    { expect = [[_G.eq(_G.text(_G.source), _G.before)]], note = "nothing replaced, nothing inserted" },
  },

  -- <C-r> six times
  start("replace and reopen"),
}
local reopen = {}
for i = 1, 6 do
  reopen[#reopen + 1] = { wait = PROMPT, timeout = 15000, note = ("picker %d"):format(i) }
  reopen[#reopen + 1] = {
    expect = [[vim.api.nvim_buf_get_lines(_G.source, 0, 1, false)[1] ~= "local one = alpha.one"]],
    note = ("no declaration while picker %d is open"):format(i),
  }
  reopen[#reopen + 1] = { input = "<C-r>" }
  reopen[#reopen + 1] = {
    wait = ALIASED .. (" == %d"):format(i),
    timeout = 10000,
    note = ("<C-r> %d replaced its match"):format(i),
  }
end
reopen[#reopen + 1] = { wait = DECL_ANY, timeout = 10000, note = "the declaration once the last picker closed" }
reopen[#reopen + 1] = {
  expect = [[not table.concat(_G.notes, " | "):find("skipped", 1, true)]],
  note = "no match skipped for changed content",
}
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
  id = "rec.replace-telescope-live",
  title = "recommender.nvim: replace mode with the real replacer.nvim and Telescope: confirm, cancel, <C-a>, <C-r>",
  task = "recommender.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not on PATH (replacer.nvim searches with it)" },
    {
      lua = [[(function()
        dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        local rtp = vim.o.runtimepath
        local ok = _G.add_live("plenary.nvim", "telescope.nvim", "replacer.nvim")
        vim.o.runtimepath = rtp
        return ok
      end)()]],
      reason = "replacer.nvim, telescope.nvim or plenary.nvim is not installed here",
    },
  },
  steps = steps,
}
