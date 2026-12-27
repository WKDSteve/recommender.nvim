---@module 'recommender.autodoc'
--- Generates helptags for recommender.nvim if missing.
--- This file is loaded exactly once at startup by Neovim.

-- Resolve plugin root directory from this file location
local source = debug.getinfo(1, "S").source
if type(source) ~= "string" then
  return
end

local file = source:sub(2)
local plugin_root = vim.fn.fnamemodify(file, ":h:h")
local doc_dir = plugin_root .. "/doc"
local tags_file = doc_dir .. "/tags"

-- Generate helptags only if necessary
if vim.fn.isdirectory(doc_dir) == 1 and vim.fn.filereadable(tags_file) == 0 then
  vim.schedule(function()
    -- `:helptags` expands its argument itself, a `$NAME` or `[1]` in the name of a folder too, and no escape keeps it
    -- from that. From inside the folder there is no name to give.
    local uv = vim.uv or vim.loop
    local cwd = uv.cwd()
    if cwd and uv.chdir(doc_dir) then
      pcall(function()
        vim.cmd("silent helptags .")
      end)
      uv.chdir(cwd)
    end
  end)
end
