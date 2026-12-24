-- ui.nvim's `recommender_badge` in a real status line: a variant a user registers and switches to with `:UI variant`.
-- The badge appears with the repeated chains and goes with them, and typing stays undisturbed: what is typed is there,
-- and the buffer is analyzed at most once per change and never for a redraw alone. That is counted, not timed.
return {
  id = "rec.statusline-variant",
  feature = "rec.statusline",
  title = "recommender.nvim: ui.nvim's badge in a real status line appears, disappears and is counted once per change",
  task = "recommender.nvim/manual-checklist-run",
  sizes = { { rows = 24, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("ui").setup({ usrcmds = true })
      require("recommender").setup({})
      require("recommender.statusline") -- the badge asks only for a loaded one
      require("ui.config.variants").register("sheet", { ui = { statusline = {
        order = { "mode", "%=", "recommender_badge", "cursor" },
        modules = { recommender_badge = require("ui.statusline.modules.recommender_badge") },
      } } })
      _G.sandbox()
      _G.open("t.lua", { "local x = 1", "" })
      local regex = require("recommender.analyzers.regex")
      local analyze = regex.analyze
      _G.counted = 0
      regex.analyze = function(...)
        _G.counted = _G.counted + 1
        return analyze(...)
      end]],
      note = "both plugins, a variant with the badge, and a count of the analyzer's runs",
    },
    { input = ":UI variant sheet<CR>" },
    { wait = [[_G.bar():find("NORMAL", 1, true) ~= nil]], timeout = 5000, note = "the variant is on the screen" },
    { expect = [[not _G.bar():find("alias suggestion", 1, true)]], note = "nothing repeated: no badge" },

    -- appears while typing
    {
      lua = [[_G.counted, _G.tick = 0, vim.api.nvim_buf_get_changedtick(0)]],
      note = "count from here",
    },
    { input = "Gialpha.one(1)<CR>alpha.one(2)<CR>alpha.one(3)", note = "type the same chain three times" },
    {
      wait = [[_G.bar():find("1 alias suggestion open for this file", 1, true) ~= nil]],
      timeout = 5000,
      note = "the badge appears, still in insert mode",
    },
    {
      expect = [[_G.eq(vim.fn.mode(), "i")
        and _G.eq(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|"), "local x = 1|alpha.one(1)|alpha.one(2)|alpha.one(3)")
        and _G.eq(vim.api.nvim_win_get_cursor(0)[2], 12)]],
      note = "every key arrived, the cursor is behind the last one",
    },
    {
      expect = [[(function()
        local changes = vim.api.nvim_buf_get_changedtick(0) - _G.tick
        assert(_G.counted >= 1 and _G.counted <= changes, ("%d counts for %d changes"):format(_G.counted, changes))
        return true
      end)()]],
      note = "counted, and not more often than the buffer changed",
    },
    {
      lua = [[_G.counted = 0
      for _ = 1, 50 do vim.cmd("redrawstatus") vim.cmd("redraw") end]],
      note = "fifty redraws without a change",
    },
    { expect = "_G.eq(_G.counted, 0)", note = "none of them counts again" },
    { input = "<Esc>gg0lll", note = "moving about" },
    { wait = [[vim.fn.mode() == "n" and vim.api.nvim_win_get_cursor(0)[2] == 3]] },
    { expect = [[_G.eq(_G.counted, 0) and _G.has(_G.bar(), "1 alias suggestion")]], note = "does not either" },

    -- and disappears
    { input = "Gdd", note = "one use fewer: below the threshold" },
    {
      wait = [[_G.bar():find("NORMAL", 1, true) ~= nil and not _G.bar():find("alias suggestion", 1, true)]],
      timeout = 5000,
      note = "the badge is gone",
    },
    { input = "u" },
    { wait = [[_G.bar():find("1 alias suggestion", 1, true) ~= nil]], timeout = 5000, note = "back with the line" },
    { input = ":enew<CR>" },
    { wait = [[not _G.bar():find("alias suggestion", 1, true)]], timeout = 5000, note = "an empty buffer has none" },
    { expect = [[_G.eq(table.concat(_G.notes, "|"):find("module", 1, true), nil)]], note = "no segment complained" },
  },
}
