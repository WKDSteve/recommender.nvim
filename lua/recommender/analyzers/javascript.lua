---@module 'recommender.analyzers.javascript'
---Regex-based JavaScript/TypeScript chain analyzer. Fast, no parser dependency.
---Same rules as analyzers/regex.lua (see `recommender.chain_analyzer`); the
---differences are the identifier character class (`$` is valid in JS/TS
---identifiers), the rendered alias (`const %s = %s;` instead of `local`) and
---the reserved words, which are valid property names (`axios.delete`).

local reserved = {}
for _, word in
  ipairs(vim.split(
    [[
arguments await break case catch class const continue debugger default delete do else enum eval export extends false
finally for function if implements import in instanceof interface let new null package private protected public return
static super switch this throw true try typeof var void while with yield]],
    "%s+"
  ))
do
  reserved[word] = true
end

return require("recommender.chain_analyzer").make({
  ident = "%w_$",
  fmt = "const %s = %s;",
  reserved = reserved,
})
