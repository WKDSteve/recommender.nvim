-- Live check: with progress_style = "float", <Esc> in the progress window (and "yes" to the abort question) cancels a
-- running `cwd` scan: no suggestion float opens, even when the stalled directory walk reports its files afterwards
-- (usrcmds.lua, `handle:on_cancel` raises the scan generation). rec.progress covers the "notify" style.
--
-- The directory walk is held back by a stand-in for `project.find_files_async`, so the key always lands in the middle
-- of the scan, whatever the speed of the machine.
return {
  id = "rec.progress-float-cancel",
  feature = "rec.progress",
  title = 'recommender.nvim: with progress_style = "float", <Esc> cancels a running scan and no suggestion float opens',
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("recommender").setup({ progress_style = "float" })
      _G.sandbox()
      _G.write("a.lua", _G.uses("alpha.one", 3))
      _G.open("c.lua", { "local x = 1" })
      -- A handle is invisible for its first 150 ms: show it at once.
      local progress = require("lib.nvim.progress")
      local create = progress.create
      progress.create = function(o)
        o.delay_ms = 0
        return create(o)
      end
      -- The walk never finishes by itself: the sheet reports its files later.
      _G.walk = nil
      require("recommender.project").find_files_async = function(_, _, _, _, opts)
        _G.walk = opts
      end
      -- <Esc> asks "Abort it?": answer yes, remember the question.
      _G.asked = nil
      require("lib.nvim.ui.dialog").yesno = function(msg, _, on_answer)
        _G.asked = msg
        on_answer(true)
      end
      -- The progress window: a float that is not the (still closed) suggestion float.
      function _G.progress_win()
        for _, w in ipairs(_G.floats()) do
          local buf = vim.api.nvim_win_get_buf(w)
          if table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), " "):find("scanning", 1, true) then
            return w
          end
        end
      end]],
    },
    { keys = ":Recommender cwd<CR>" },
    {
      wait = "_G.walk ~= nil and _G.progress_win() ~= nil",
      timeout = 5000,
      note = "the scan is running, its progress window is open",
    },
    { expect = "not _G.walk.is_cancelled()", note = "not cancelled yet" },
    { lua = "vim.api.nvim_set_current_win(_G.progress_win())", note = "focus the progress window" },
    { keys = "<Esc>" },
    { wait = "_G.asked ~= nil", timeout = 5000 },
    { expect = [[_G.has(_G.asked, "still running")]], note = "<Esc> asks whether to abort" },
    { expect = "_G.walk.is_cancelled()", note = "yes raised the scan generation" },
    {
      lua = [[_G.walk.on_done({ _G.root .. "/a.lua" }, false)
      vim.wait(500)]],
      note = "the stalled walk reports its file afterwards",
    },
    { expect = [[not require("ui.kit").chooser.is_open()]], note = "no suggestion float opened" },
  },
}
