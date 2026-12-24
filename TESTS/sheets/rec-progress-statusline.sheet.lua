-- progress_style = "statusline" in a real status line: ui.nvim's shipped variant "default", whose segment
-- `plugin_progress` shows what lib.nvim's progress registry holds. While the scan of `:Recommender cwd` runs, its text
-- stands in the status line and the editor takes input; when the scan is over the text goes away by itself. The scan
-- is held between its walk and its read until the sheet lets it go, so nothing here depends on how fast it is.
return {
  id = "rec.progress-statusline",
  feature = "rec.progress",
  title = 'recommender.nvim: with progress_style = "statusline" the scan stands in ui.nvim\'s status line while it runs',
  task = "recommender.nvim/manual-checklist-run",
  sizes = { { rows = 24, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("ui").setup({ usrcmds = true })
      require("recommender").setup({ progress_style = "statusline" })
      _G.sandbox()
      _G.write("a.lua", _G.uses("alpha.one", 3))
      _G.write("sub/b.lua", _G.uses("alpha.one", 2))
      _G.open("c.lua", { "local x = 1" })
      local project = require("recommender.project")
      local read = project.read_lines_async
      project.read_lines_async = function(...)
        local args = { ... }
        _G.let_go = function()
          read(unpack(args))
        end
      end]],
      note = "the plugin, a small tree, the read held back",
    },
    { input = ":UI variant default<CR>", note = "ui.nvim's own status line" },
    { wait = [[_G.bar():find("NORMAL", 1, true) ~= nil]], timeout = 5000, note = "it is on the screen" },
    { expect = [[not _G.bar():find("[recommender]", 1, true)]], note = "with nothing of a scan" },
    { input = ":Recommender cwd<CR>" },
    {
      wait = [[_G.bar():find("[recommender] scanning 3 files", 1, true) ~= nil]],
      timeout = 10000,
      note = "the running scan is in it, without a key or a redraw from here",
    },
    { input = "ihello <Esc>", note = "type meanwhile" },
    { wait = [[vim.fn.mode() == "n" and vim.api.nvim_get_current_line() == "hello local x = 1"]] },
    {
      expect = [[_G.has(_G.bar(), "[recommender]") and not _G.open_float()]],
      note = "the scan still stands there, no result yet",
    },
    { lua = "_G.let_go()", note = "the read goes on" },
    { wait = "_G.open_float()", timeout = 10000, note = "the result" },
    { expect = [[_G.has(_G.text(), "alpha.one (5 hits)")]] },
    {
      wait = [[not _G.bar():find("[recommender]", 1, true)]],
      timeout = 10000,
      note = "the scan is gone from the status line, again by itself",
    },
    { expect = [[#require("lib.nvim.progress.styles.statusline").active() == 0]], note = "and from the registry" },
  },
}
