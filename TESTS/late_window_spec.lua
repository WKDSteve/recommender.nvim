-- TESTS/late_window_spec.lua -- the cwd scan takes its time and the picker stays open while another window is entered:
-- an alias goes into the buffer `:Recommender` was called in, and the focus stays.
--
-- The whole command with its real scan of a temp folder; only the picker (`ui.kit`) is a stand-in.
if not package.loaded["ui.kit"] then
  package.loaded["ui.kit"] = {}
end

return function(H)
  local api = vim.api
  local kit = package.loaded["ui.kit"]
  local home, shown, hidden, cwd = api.nvim_get_current_win(), api.nvim_get_current_buf(), vim.o.hidden, vim.fn.getcwd()
  local saved = { select = kit.select, chooser = kit.chooser, notify = vim.notify }
  vim.o.hidden = true

  -- the picker as it is seen from here: a float that is entered when it opens
  local picker
  kit.select = function(o)
    local buf = api.nvim_create_buf(false, true)
    local back = api.nvim_get_current_win()
    local win = api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 20, height = 3 })
    picker = {
      bufnr = buf,
      close = function()
        if api.nvim_win_is_valid(win) then
          api.nvim_win_close(win, true)
          api.nvim_buf_delete(buf, { force = true })
        end
        if api.nvim_win_is_valid(back) then
          api.nvim_set_current_win(back)
        end
      end,
      pick = function()
        picker.close()
        o.on_select(o.items[1])
      end,
    }
    return picker
  end
  kit.chooser = {
    close = function()
      if picker then
        picker.close()
      end
    end,
    is_open = function()
      return false
    end,
  }
  local said
  vim.notify = function(msg)
    said[#said + 1] = tostring(msg)
  end

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local chains = {}
  for i = 1, 6 do
    chains[i] = ("vim.api.f%d()"):format(i)
  end
  vim.fn.writefile(chains, dir .. "/scanned.lua")
  vim.cmd.cd(vim.fn.fnameescape(dir))
  require("recommender.bindings.usrcmds").setup(require("recommender.config").setup({ progress_style = "none" }))

  local bufs, a, b = {}, nil, nil
  ---@param text string
  local function lua_window(text)
    local buf = api.nvim_create_buf(true, false)
    bufs[#bufs + 1] = buf
    api.nvim_buf_set_lines(buf, 0, -1, false, { text .. "1", text .. "2" })
    api.nvim_win_set_buf(0, buf)
    vim.bo[buf].filetype = "lua"
    api.nvim_win_set_cursor(0, { 2, 0 })
    return { win = api.nvim_get_current_win(), buf = buf }
  end
  local function text(t)
    return table.concat(api.nvim_buf_get_lines(t.buf, 0, -1, false), "|")
  end

  ---@param when "scan"|"picker"  what is waited for while the other window is entered
  ---@param act fun()
  ---@param before? fun()
  ---@param cmd? string
  local function detour(when, act, before, cmd)
    api.nvim_set_current_win(home)
    vim.cmd("silent! only!")
    picker, said = nil, {}
    b = lua_window("b")
    vim.cmd("split")
    a = lua_window("a")
    vim.cmd(cmd or "Recommender cwd regex 2")
    if when == "scan" then
      api.nvim_set_current_win(b.win)
    end
    H.wait_until(function()
      return picker ~= nil
    end, "the picker opened")
    api.nvim_set_current_win(b.win)
    if before then
      before()
    end
    act()
    vim.wait(50)
    H.eq(text(b), "b1|b2", "the other buffer")
  end

  local function pick()
    picker.pick()
    api.nvim_set_current_win(b.win)
  end
  local function insert_all()
    for _, map in ipairs(api.nvim_buf_get_keymap(picker.bufnr, "n")) do
      if map.lhs == "A" then
        map.callback()
      end
    end
    api.nvim_set_current_win(b.win)
  end

  local INSERTED = "a1|local api = vim.api|a2"
  for what, act in pairs({ pick = pick, ["insert all"] = insert_all }) do
    for _, when in ipairs({ "scan", "picker" }) do
      local name = what .. ", left during the " .. when
      detour(when, act)
      H.eq(text(a), INSERTED, name .. ": the alias where it was asked for")
      H.eq(api.nvim_get_current_win(), b.win, name .. ": the focus stays")

      detour(when, act, function()
        api.nvim_win_close(a.win, true)
      end)
      H.eq(text(a), INSERTED, name .. ": window closed, still in the buffer")

      detour(when, act, function()
        api.nvim_buf_delete(a.buf, { force = true })
      end)
      H.ok(
        table.concat(said):find("nothing inserted: local api = vim.api", 1, true),
        name .. ": buffer closed, said: " .. vim.inspect(said)
      )
    end
  end

  -- replace mode: `:Replace … %` is about the asked buffer
  local ran
  api.nvim_create_user_command("Replace", function()
    ran = api.nvim_get_current_buf()
  end, { nargs = "*" })
  detour("scan", pick, nil, "Recommender --replace cwd regex 2")
  H.eq(ran, a.buf, "replace mode: runs on the asked buffer")
  ran = nil
  detour("scan", pick, function()
    api.nvim_win_close(a.win, true)
  end, "Recommender --replace cwd regex 2")
  H.eq(ran, nil, "replace mode, window closed: does not run on another buffer")
  H.ok(table.concat(said):find("nothing replaced: local api = vim.api", 1, true), "replace mode, window closed: said")

  pcall(api.nvim_del_user_command, "Replace")
  pcall(api.nvim_del_augroup_by_name, "RecommenderNvimReplaceInsert")
  H.drop_user_command("Recommender")
  kit.select, kit.chooser, vim.notify = saved.select, saved.chooser, saved.notify
  api.nvim_set_current_win(home)
  vim.cmd("silent! only!")
  api.nvim_win_set_buf(home, shown)
  for _, buf in ipairs(bufs) do
    pcall(api.nvim_buf_delete, buf, { force = true })
  end
  vim.cmd.cd(vim.fn.fnameescape(cwd))
  vim.o.hidden = hidden
end
