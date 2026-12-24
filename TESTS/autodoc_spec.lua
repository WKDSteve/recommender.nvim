-- TESTS/autodoc_spec.lua — plugin/recommender_autodoc.lua writes the missing doc/tags of the checkout it lies in, whatever
-- the folder of it is called: `:helptags` expands a `$NAME` or `[1]` in its argument, escaped or not.

return function(H)
  local NAME = "RECOMMENDER_NVIM_AUTODOC_SPEC"
  local MARK = "let recommender_autodoc_spec = 1" -- a global variable; without `g:`, as Windows takes no `:` in a name
  local names = { "a b", "$" .. NAME, "+" .. MARK, "50%", "a#b", "a'b", "a[1]" }
  if vim.fn.has("win32") == 0 then
    vim.list_extend(names, { "a\n" .. MARK, "a|" .. MARK })
  end

  local plugin = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))) .. "/plugin/recommender_autodoc.lua"
  local base = vim.fn.tempname()
  local cwd = vim.uv.cwd()
  vim.env[NAME] = "val"

  local function make(name)
    vim.fn.mkdir(base .. "/" .. name .. "/doc", "p")
    vim.fn.mkdir(base .. "/" .. name .. "/plugin", "p")
    vim.fn.writefile({ "*autodoc-spec*" }, base .. "/" .. name .. "/doc/x.txt")
    assert(vim.uv.fs_copyfile(plugin, base .. "/" .. name .. "/plugin/autodoc.lua"))
  end
  -- in two parts: a literal that names the file makes the tags of this checkout an input of the spec for testing.nvim,
  -- and in a fresh clone they are written while the suite runs
  local function tags_of(name)
    return base .. "/" .. name .. "/doc" .. "/tags"
  end
  make("val") -- the folder `$NAME` points at: nothing is written there

  local bad = {}
  for _, name in ipairs(names) do
    make(name)
    dofile(base .. "/" .. name .. "/plugin/autodoc.lua")
    local tags = tags_of(name)
    vim.wait(100, function()
      return vim.uv.fs_stat(tags) ~= nil
    end, 5)
    local st = vim.uv.fs_stat(tags)
    if not st or st.size == 0 then
      bad[#bad + 1] = vim.inspect(name)
    end
  end
  local foreign = vim.uv.fs_stat(tags_of("val"))
  local after, ran = vim.uv.cwd(), vim.g.recommender_autodoc_spec

  vim.g.recommender_autodoc_spec = nil
  vim.env[NAME] = nil
  vim.fn.delete(base, "rf")
  H.eq(table.concat(bad, ", "), "", "every folder got its tags")
  H.eq(foreign, nil, "the folder of the variable is left alone")
  H.eq(after, cwd, "the working directory is the same")
  H.eq(ran, nil, "nothing of a name is run")
end
