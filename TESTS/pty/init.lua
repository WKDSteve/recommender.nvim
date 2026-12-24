-- TESTS/pty/init.lua -- the editor of the terminal spec (TESTS/pty_replace_alias_spec.lua): a real Neovim in
-- tmux (WSL on Windows) with recommender.nvim, replacer.nvim on its fzf engine, pickers.nvim and a real
-- fzf-lua, started as
--
--   nvim --clean -c "luafile <this file>"
--
-- Everything variable comes from the environment (the spec sets it): REC_PTY_ROOT (recommender.nvim),
-- REC_PTY_RTP (comma separated runtimepath entries) and REC_PTY_CASE, the fzf-lua setup under test:
--   split   winopts.split = "enew", the picker reuses the current window (no WinClosed)
--   filter  the default float, the <C-f> filter of pickers.refine between two pickers
--   tmux    fzf-tmux in a tmux pane below (no Neovim window at all)
-- The project is a fresh temp directory with one Lua file that uses `alpha.one` six times.

local root = assert(vim.env.REC_PTY_ROOT, "REC_PTY_ROOT")
local case = vim.env.REC_PTY_CASE or "split"
vim.opt.shortmess:append("I")
vim.o.laststatus = 0
vim.o.swapfile = false
vim.o.hidden = true
vim.opt.rtp:prepend(root)
for dir in (vim.env.REC_PTY_RTP or ""):gmatch("[^,]+") do
  vim.opt.rtp:append(dir)
end
vim.cmd("runtime! plugin/fzf-lua.lua")
vim.cmd("runtime! plugin/replacer.lua")
vim.cmd("runtime! plugin/recommender.lua")

-- Every notification also lands in a list the spec can print with :RecPtyNotes.
local notes = {}
local notify = vim.notify
vim.notify = function(msg, ...)
  notes[#notes + 1] = tostring(msg)
  return notify(msg, ...)
end
vim.api.nvim_create_user_command("RecPtyNotes", function()
  vim.cmd.echo(vim.fn.string("NOTES: " .. table.concat(notes, " / ")))
end, {})
-- Whether the run-end watcher of recommender is still armed, for the tmux case.
vim.api.nvim_create_user_command("RecPtyArmed", function()
  local function armed()
    local ok, list = pcall(vim.api.nvim_get_autocmds, { group = "RecommenderNvimReplaceInsert" })
    return ok and #list > 0
  end
  -- it may still be about to go
  vim.wait(10000, function()
    return not armed()
  end)
  vim.cmd.echo(vim.fn.string("ARMED: " .. tostring(armed())))
end, {})
-- Every ReplacerDone, so the spec can tell "never fired" from "fired, not applied". The command waits for the first one.
local done = {}
vim.api.nvim_create_autocmd("User", {
  pattern = "ReplacerDone",
  callback = function(args)
    local d = type(args.data) == "table" and args.data or {}
    done[#done + 1] = ("%s/%s"):format(tostring(d.reason), tostring(d.applied))
  end,
})
vim.api.nvim_create_user_command("RecPtyDone", function()
  vim.wait(10000, function()
    return #done > 0
  end)
  vim.cmd.echo(vim.fn.string("DONE: [" .. table.concat(done, ",") .. "]"))
end, {})

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local lines = {}
for i = 1, 6 do
  lines[#lines + 1] = ("local v%d = alpha.one(%d)"):format(i, i)
end
lines[#lines + 1] = "return v1"
vim.fn.writefile(lines, dir .. "/t.lua")
vim.cmd.cd(vim.fn.fnameescape(dir))

local fzf = {}
if case == "split" then
  fzf = { winopts = { split = "enew" } }
elseif case == "tmux" then
  -- Lines, not a percentage: fzf-tmux makes `split-window -p` of "60%", which tmux 3.4 refuses ("size missing").
  -- No <F5> (turn the preview): fzf-lua binds it with `transform` under fzf-tmux, and fzf before 0.45 ends with
  -- "unknown action". Either way no pane opens and the picker never shows (Ubuntu 24.04 has both versions).
  fzf = {
    fzf_bin = "fzf-tmux",
    fzf_tmux_opts = { ["-d"] = "19" },
    keymap = { builtin = { ["<F5>"] = false } },
  }
end

if case == "tmux" then
  -- The pane of fzf-tmux gets the environment of the tmux session, not that of this editor, and fzf-tmux hands over
  -- only the FZF_DEFAULT_* names. Without $FZF_LUA_SERVER the command that fills the list asks no editor (or the one
  -- the tests run in, by $NVIM), and the list stays at 0/0.
  require("fzf-lua")
  local set = vim.system({ "tmux", "set-environment", "FZF_LUA_SERVER", vim.g.fzf_lua_server }):wait()
  assert(set.code == 0, "tmux set-environment: " .. tostring(set.stderr))
end

require("pickers").setup({ engine = "fzf" })
require("replacer").setup({ engine = "fzf", search_engine = "vimgrep", write_changes = false, fzf = fzf })
require("recommender").setup({})
vim.cmd.edit("t.lua")
-- the spec types only after this line is on the screen
vim.cmd("echo 'PTY-READY " .. case .. "'")
