-- TESTS/usrcmds_spec.lua — recommender.bindings.usrcmds's pure dispatch
-- helpers: `classify_pos_args` (order-independent scope/analyzer/threshold
-- classification) and `resolve_cfile` (<cfile> resolution for `:Recommender
-- cfile`), both exposed via `M._internal`.
--
-- usrcmds.lua requires recommender.float.rendering and recommender.float.
-- keymaps at module load, and both of those require "ui.kit" (ui.nvim) at
-- their own module load -- unavailable in this repo's own CI (only lib.nvim
-- is checked out as a sibling there, see TESTS/README.md). Neither function
-- under test here calls into `kit` at all, so a minimal stub dropped into
-- `package.loaded["ui.kit"]` *before* the first `require` of any of these
-- three modules is enough to unlock them, without needing a real ui.nvim
-- checkout anywhere -- see TESTS/rendering_spec.lua and
-- TESTS/float_keymaps_spec.lua for the same technique against the other two.
if not package.loaded["ui.kit"] then
  package.loaded["ui.kit"] = {}
end

return function(H)
  local usrcmds = require("recommender.bindings.usrcmds")
  local classify_pos_args = usrcmds._internal.classify_pos_args
  local resolve_cfile = usrcmds._internal.resolve_cfile

  -- classify_pos_args: order-independence -------------------------------------
  do
    local analyzer, threshold, scope = classify_pos_args({ "cwd", "javascript", "5" })
    H.eq(analyzer, "javascript", "analyzer classified regardless of slot")
    H.eq(threshold, 5, "threshold classified regardless of slot")
    H.eq(scope, "cwd", "scope classified regardless of slot")
  end

  do
    local analyzer, threshold, scope = classify_pos_args({ "javascript", "cwd", "5" })
    H.eq(analyzer, "javascript", "same result, args reordered (1)")
    H.eq(threshold, 5, "same result, args reordered (1)")
    H.eq(scope, "cwd", "same result, args reordered (1)")
  end

  do
    local analyzer, threshold, scope = classify_pos_args({ "5", "javascript", "cwd" })
    H.eq(analyzer, "javascript", "same result, args reordered (2)")
    H.eq(threshold, 5, "same result, args reordered (2)")
    H.eq(scope, "cwd", "same result, args reordered (2)")
  end

  do
    local analyzer, threshold, scope = classify_pos_args({})
    H.falsy(analyzer, "no tokens -> no analyzer")
    H.falsy(threshold, "no tokens -> no threshold")
    H.falsy(scope, "no tokens -> no scope")
  end

  do
    local analyzer, threshold, scope = classify_pos_args({ "7" })
    H.falsy(analyzer, "a lone number is not an analyzer")
    H.eq(threshold, 7, "...but is the threshold")
    H.falsy(scope, "a lone number is not a scope")
  end

  -- Each category takes only its first match; a second candidate for an
  -- already-filled category is not reassigned, and (for scope/analyzer
  -- names, which are not numbers) is not picked up by `tonumber` either --
  -- it is simply dropped.
  do
    local analyzer, threshold, scope = classify_pos_args({ "cwd", "path" })
    H.eq(scope, "cwd", "the first scope name wins")
    H.falsy(analyzer, "'path' does not double as an analyzer name")
    H.falsy(threshold, "...nor does it parse as a number, so the threshold stays unset")
  end

  do
    local analyzer, threshold, scope = classify_pos_args({ "3", "5" })
    H.eq(threshold, 3, "the first numeric token wins the threshold slot")
    H.falsy(analyzer, "a second number is not an analyzer")
    H.falsy(scope, "a second number is not a scope")
  end

  -- A token matching none of the three is reported, not dropped (ERR-10):
  -- "no argument" and "a garbage argument" must not look identical.
  do
    local analyzer, threshold, scope, unrecognized = classify_pos_args({ "javascrpt" })
    H.falsy(analyzer, "a near-miss token is not treated as the analyzer")
    H.falsy(threshold, "...nor coerced into a threshold")
    H.falsy(scope, "...nor a scope")
    H.eq(#unrecognized, 1, "the unrecognized token is reported")
    H.eq(unrecognized[1], "javascrpt", "...by its own text")
  end

  -- A second candidate for an already-filled category is unrecognized too,
  -- not silently absorbed -- {"cwd", "path"} used to leave "path" with no
  -- trace at all once "cwd" had already claimed the scope slot.
  do
    local _, _, scope, unrecognized = classify_pos_args({ "cwd", "path" })
    H.eq(scope, "cwd", "the first scope name still wins the slot")
    H.eq(#unrecognized, 1, "the second scope-shaped token is reported")
    H.eq(unrecognized[1], "path", "...by its own text")
  end

  -- Every token classifies cleanly -> nothing unrecognized.
  do
    local _, _, _, unrecognized = classify_pos_args({ "cwd", "javascript", "5" })
    H.eq(#unrecognized, 0, "a fully valid token set reports nothing unrecognized")
  end

  -- resolve_cfile ---------------------------------------------------------------
  do
    local root = vim.fs.normalize(vim.fn.getcwd()) .. "/TESTS/.fixture_usrcmds"
    vim.fn.delete(root, "rf")
    vim.fn.mkdir(root, "p")
    -- Resolved, as in sessions.nvim's harness: `findfile` answers with the real path, so a
    -- checkout reached through a link (a packaged app's redirected AppData, the snapshot
    -- worktree of `ci commit`, a symlinked repository) would otherwise compare unequal to itself.
    root = vim.fs.normalize(vim.uv.fs_realpath(root) or root)
    vim.fn.mkdir(root .. "/bufdir", "p")
    vim.fn.mkdir(root .. "/pathdir", "p")
    vim.fn.writefile({ "in bufdir" }, root .. "/bufdir/foo.txt")
    vim.fn.writefile({ "in pathdir" }, root .. "/pathdir/bar.txt")

    local saved_path = vim.o.path

    -- nil/empty <cfile> -> the "nothing under the cursor" message, not a crash.
    do
      local path, err = resolve_cfile(nil, 0)
      H.falsy(path, "nil cfile resolves to nothing")
      H.eq(err, "no file name under the cursor", "...with the expected message")

      local path2, err2 = resolve_cfile("", 0)
      H.falsy(path2, "empty cfile resolves to nothing")
      H.eq(err2, "no file name under the cursor", "...with the same message")
    end

    -- Literal path, readable as typed (independent of any buffer).
    do
      local literal = root .. "/bufdir/foo.txt"
      local buf = H.scratch({ "" })
      local path, err = resolve_cfile(literal, buf)
      H.wipe(buf)
      H.eq(path, vim.fn.fnamemodify(literal, ":p"), "a literally-readable cfile resolves as-is")
      H.falsy(err, "...with no error")
    end

    -- Relative to the source buffer's own directory.
    do
      local buf = H.scratch({ "" })
      vim.api.nvim_buf_set_name(buf, root .. "/bufdir/dummy_source.lua")
      local path, err = resolve_cfile("foo.txt", buf)
      H.wipe(buf)
      H.eq(
        path,
        vim.fn.fnamemodify(root .. "/bufdir/foo.txt", ":p"),
        "a bare filename resolves relative to the buffer's directory"
      )
      H.falsy(err, "...with no error")
    end

    -- Not literal, not next to the buffer, but found via 'path'. `findfile`
    -- returns a native-separator path (backslashes on Windows) regardless of
    -- which slash style `vim.o.path` was given in, so the comparison
    -- normalizes before asserting -- same reasoning as TESTS/project_spec.lua's
    -- sync-vs-async path comparison.
    do
      vim.o.path = vim.o.path .. "," .. root .. "/pathdir"
      local buf = H.scratch({ "" })
      vim.api.nvim_buf_set_name(buf, root .. "/bufdir/dummy_source2.lua") -- no bar.txt here
      local path, err = resolve_cfile("bar.txt", buf)
      H.wipe(buf)
      H.eq(
        vim.fs.normalize(path),
        vim.fs.normalize(root .. "/pathdir/bar.txt"),
        "falls back to 'path' when neither the literal nor the buffer-relative candidate exists"
      )
      H.falsy(err, "...with no error")
    end

    -- An unnamed buffer (bufname == "") skips the buffer-relative candidate
    -- entirely rather than erroring on an empty base directory.
    do
      local buf = H.scratch({ "" }) -- freshly created, never named
      local path, err = resolve_cfile("bar.txt", buf)
      H.wipe(buf)
      H.eq(vim.fs.normalize(path), vim.fs.normalize(root .. "/pathdir/bar.txt"), "an unnamed buffer still resolves via 'path'")
      H.falsy(err, "...with no error")
    end

    -- Found nowhere -> nil plus a message naming the file.
    do
      local buf = H.scratch({ "" })
      vim.api.nvim_buf_set_name(buf, root .. "/bufdir/dummy_source3.lua")
      local path, err = resolve_cfile("does_not_exist.txt", buf)
      H.wipe(buf)
      H.falsy(path, "an unresolvable cfile returns nil")
      H.eq(err, [[no readable file found for "does_not_exist.txt" under the cursor]], "...with a message naming the file")
    end

    vim.o.path = saved_path
    vim.fn.delete(root, "rf")
  end

  -- resolve_request: precedence of flags, tokens and config -------------------
  do
    local resolve_request = usrcmds._internal.resolve_request
    local cfg = { analyzer = "regex", threshold = 3 }

    local req = resolve_request(cfg, false, {}, false, nil)
    H.eq(req.analyzer_name, "regex", "defaults: the configured analyzer")
    H.eq(req.scope, "buffer", "defaults: buffer scope")
    H.eq(req.threshold, 3, "defaults: the configured threshold")
    H.eq(req.replace_mode, false, "defaults: replace mode off")

    req = resolve_request(cfg, true, { "python", "path", "9" }, false, nil)
    H.eq(
      vim.inspect({ req.analyzer_name, req.scope, req.threshold, req.replace_mode }),
      vim.inspect({ "python", "path", 9, true }),
      "tokens override analyzer, scope and threshold in any slot"
    )

    req = resolve_request(cfg, false, { "7" }, true, 2)
    H.eq(
      vim.inspect({ req.scope, req.threshold }),
      vim.inspect({ "cwd", 2 }),
      "--cwd selects cwd scope; --threshold wins over a bare number"
    )

    req = resolve_request(cfg, false, { "line" }, true, nil)
    H.eq(
      vim.inspect({ req.scope, req.threshold }),
      vim.inspect({ "line", 1 }),
      "an explicit scope beats --cwd; line scope defaults to threshold 1"
    )

    req = resolve_request(cfg, false, { "line", "4" }, false, nil)
    H.eq(req.threshold, 4, "line scope keeps an explicitly typed threshold")

    req = resolve_request({}, false, {}, false, nil)
    H.eq(req.analyzer_name, "regex", "a partial setup falls back to the regex analyzer")

    -- A threshold setup() would refuse is named and ignored: the default stays.
    do
      local saved_notify, warned = vim.notify, {}
      vim.notify = function(msg)
        warned[#warned + 1] = msg
      end
      local nan = tonumber("nan")
      local cases = {
        { {}, 0, 3, "--threshold=0" },
        { {}, -2, 3, "--threshold=-2" },
        { {}, nan, 3, "--threshold=nan" },
        { { "0" }, nil, 3, "positional 0" },
        { { "-4" }, nil, 3, "positional -4" },
        { { "nan" }, nil, 3, "positional nan" },
        { {}, math.huge, 3, "--threshold=inf" },
        { { "inf" }, nil, 3, "positional inf" },
        { { "2.5" }, nil, 3, "positional 2.5" },
        { { "line" }, 0, 1, "line scope keeps its own default" },
        { { "7" }, 0, 7, "a refused flag leaves a good positional number" },
      }
      local ok, err = pcall(function()
        for _, case in ipairs(cases) do
          local pos, flag, want, label = case[1], case[2], case[3], case[4]
          warned = {}
          local got = resolve_request(cfg, false, pos, false, flag)
          H.eq(got.threshold, want, label)
          H.ok(#warned == 1 and warned[1]:find("is not an integer >= 1", 1, true), label .. ": one message")
        end
      end)
      vim.notify = saved_notify
      H.ok(ok, err)
    end

    local saved = vim.notify
    local seen = {}
    vim.notify = function(msg)
      seen[#seen + 1] = msg
    end
    req = resolve_request(cfg, false, { "bogus" }, false, nil)
    vim.notify = saved
    H.falsy(req, "an unrecognized token yields no request")
    H.ok(#seen == 1 and seen[1]:find("bogus", 1, true) ~= nil, "...and one notification naming it")
  end

  -- Directories a scan could not list are named in one warning -----------------
  do
    local project = require("recommender.project")
    local rendering = require("recommender.float.rendering")
    local progress = require("recommender.util.progress")
    local saved = {
      find = project.find_files_async,
      close = rendering.close,
      is_open = rendering.is_open,
      create = progress.create,
      notify = vim.notify,
    }
    local said, finished = {}, false
    project.find_files_async = function(_, _, _, _, opts)
      local errors = {}
      for _, name in ipairs({ "a", "b", "c", "d", "e" }) do
        errors[#errors + 1] = { path = "/x/" .. name, err = "EACCES: permission denied: /x/" .. name }
      end
      opts.on_done({}, false, errors)
      finished = true
    end
    rendering.close = function() end
    rendering.is_open = function()
      return false
    end
    progress.create = function()
      return nil
    end
    vim.notify = function(msg)
      said[#said + 1] = msg
    end

    local had_command = vim.fn.exists(":Recommender") == 2
    local buf = H.scratch({ "vim.api.a()" })
    local ok, err = pcall(function()
      usrcmds.setup({ threshold = 2, cwd_ignore = {}, cwd_max_files = 0 })
      vim.cmd("Recommender cwd")
      H.wait_until(function()
        return finished
      end, "the cwd scan ran")
      vim.wait(50)
      local warnings = {}
      for _, msg in ipairs(said) do
        if msg:find("could not list", 1, true) then
          warnings[#warnings + 1] = msg
        end
      end
      H.eq(#warnings, 1, "one warning for all of them: " .. table.concat(said, " | "))
      local want = "cwd scan could not list 5 directories: /x/a (EACCES), /x/b (EACCES), /x/c (EACCES) and 2 more"
      H.ok(warnings[1]:find(want, 1, true), warnings[1])
    end)
    project.find_files_async = saved.find
    rendering.close = saved.close
    rendering.is_open = saved.is_open
    progress.create = saved.create
    vim.notify = saved.notify
    H.drop_user_command("Recommender", had_command)
    H.wipe(buf)
    H.ok(ok, err)
  end

  -- A scan still in flight is superseded by whatever comes next ---------------
  -- A `cwd` scan finishes on a later tick. A newer invocation (or closing the
  -- float with the command) must win over it, or the old results replace it.
  do
    local rendering = require("recommender.float.rendering")
    local project = require("recommender.project")
    local progress = require("recommender.util.progress")
    local saved = {
      open = rendering.open,
      close = rendering.close,
      is_open = rendering.is_open,
      find = project.find_files_async,
      read = project.read_lines_async,
      create = progress.create,
      notify = vim.notify,
    }
    local float_open, titles, scans, reads = false, {}, {}, {}
    rendering.open = function(_, title)
      float_open = true
      titles[#titles + 1] = title
    end
    rendering.close = function()
      float_open = false
    end
    rendering.is_open = function()
      return float_open
    end
    project.find_files_async = function(_, _, _, _, opts)
      scans[#scans + 1] = opts
    end
    project.read_lines_async = function(_, opts)
      reads[#reads + 1] = opts
    end
    progress.create = function()
      return nil
    end
    vim.notify = function() end

    local had_command = vim.fn.exists(":Recommender") == 2
    local buf = H.scratch({ "vim.api.a()", "vim.api.b()" })
    local ok, err = pcall(function()
      usrcmds.setup({ threshold = 2, cwd_ignore = {}, cwd_max_files = 0 })

      ---Finish scan `n` as if its files had been found and read.
      local function finish_scan(n)
        local reads_before = #reads
        scans[n].on_done({ "x.lua" }, false)
        if #reads > reads_before then
          reads[#reads].on_done({ "old.chain.x()", "old.chain.y()" }, 0)
        end
      end

      vim.cmd("Recommender cwd")
      H.wait_until(function()
        return #scans == 1
      end, "the cwd scan started")
      vim.cmd("Recommender")
      H.wait_until(function()
        return #titles == 1
      end, "the buffer run opened its float")
      finish_scan(1)
      H.eq(#titles, 1, "the older scan does not replace the newer float: " .. table.concat(titles, " | "))

      -- Closing with the command cancels, too: a refresh may still be scanning.
      float_open = false
      vim.cmd("Recommender cwd")
      H.wait_until(function()
        return #scans == 2
      end, "the second cwd scan started")
      float_open = true
      vim.cmd("Recommender")
      finish_scan(2)
      H.eq(#titles, 1, "a float closed by the command is not reopened by a pending scan")

      -- `q`/`<Esc>` close the float inside ui.kit, without the command: a refresh still scanning stays silent.
      local keymaps = require("recommender.float.keymaps")
      local attach, state = keymaps.attach_extra, nil
      local open = rendering.open
      rendering.open = function(items, title)
        open(items, title)
        return { bufnr = buf }
      end
      keymaps.attach_extra = function(_, s)
        state = s
      end
      local refreshed, refresh_err = pcall(function()
        float_open = false
        vim.cmd("Recommender cwd")
        H.wait_until(function()
          return #scans == 3
        end, "the third cwd scan started")
        finish_scan(3)
        H.eq(#titles, 2, "the cwd run opened its float")
        state.refresh()
        finish_scan(4)
        H.eq(#titles, 3, "a refresh updates the open float")
        state.refresh()
        float_open = false -- q
        finish_scan(5)
        H.eq(#titles, 3, "a float closed with q is not reopened by a pending refresh")
      end)
      keymaps.attach_extra, rendering.open = attach, open
      H.ok(refreshed, refresh_err)
    end)

    rendering.open, rendering.close, rendering.is_open = saved.open, saved.close, saved.is_open
    project.find_files_async, project.read_lines_async = saved.find, saved.read
    progress.create, vim.notify = saved.create, saved.notify
    H.wipe(buf)
    H.drop_user_command("Recommender", had_command)
    H.ok(ok, err)
  end

  -- :Recommender on an empty line: there is no file name under the cursor, and
  -- only `cfile` scope may ask for one (E446 otherwise) ------------------------
  do
    local rendering = require("recommender.float.rendering")
    local is_open, close, notify = rendering.is_open, rendering.close, vim.notify
    local had_command = vim.fn.exists(":Recommender") == 2
    local messages = {}
    rendering.is_open = function()
      return false
    end
    rendering.close = function() end
    vim.notify = function(msg)
      messages[#messages + 1] = tostring(msg)
    end

    local function said(text)
      for _, msg in ipairs(messages) do
        if msg:find(text, 1, true) then
          return true
        end
      end
      return false
    end

    local previous = vim.api.nvim_get_current_buf()
    local buf = H.scratch({ "" })
    local ok, err = pcall(function()
      usrcmds.setup(require("recommender.config").get())

      vim.cmd("Recommender")
      H.wait_until(function()
        return said("No suggestions")
      end, "a bare :Recommender runs through on an empty line")

      vim.cmd("Recommender cfile")
      H.wait_until(function()
        return said("no file name under the cursor")
      end, "cfile scope on an empty line names what is missing")
    end)

    rendering.is_open, rendering.close, vim.notify = is_open, close, notify
    H.drop_user_command("Recommender", had_command)
    vim.api.nvim_set_current_buf(previous)
    H.wipe(buf)
    H.ok(ok, tostring(err))
  end
end
