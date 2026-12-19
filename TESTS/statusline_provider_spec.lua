-- recommender.statusline follows the statusline provider contract of lib.nvim (`Lib.Statusline.Provider`): `status` is
-- a string for no buffer, the current one and an invalid one, `lualine_component` a function, `invalidate` a function.

return function(H)
  local had_group = pcall(vim.api.nvim_get_autocmds, { group = "recommender_statusline" })
  local ok, problems = require("lib.nvim.ui.statusline.provider").check(require("recommender.statusline"))
  H.ok(ok, "holds to lib.nvim.ui.statusline.provider.check: " .. table.concat(problems, "; "))
  if not had_group then
    pcall(vim.api.nvim_del_augroup_by_name, "recommender_statusline")
    package.loaded["recommender.statusline"] = nil
  end
end
