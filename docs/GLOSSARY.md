# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in recommender.nvim and where to
read more. How to use the command is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Chain** | A dotted name such as `vim.api` or `table.insert` that repeats often enough to be worth an alias. | [FEATURES.md](FEATURES.md) |
| **Alias** | The short declaration suggested for a chain, `local api = vim.api`. It is for readability: under LuaJIT it brings no measurable speed. | [FEATURES.md](FEATURES.md#perf-analyzer-analyzer--perf) |
| **Threshold** | How high the hit count must be before something is suggested (default 3, 1 in the `line` scope). The regex-based analyzers count the lines a chain appears on, `treesitter` every occurrence. | [FEATURES.md](FEATURES.md#threshold-positional---thresholdn-or-a-count) |
| **Analyzer** | The part that reads the code: `regex` (default) and `treesitter` for Lua, `javascript` for JS/TS, `python`, and `perf`. | [FEATURES.md](FEATURES.md#five-analyzer-backends) |
| **Perf analyzer** (`perf`) | Not a chain counter: it flags four Lua patterns with a measured speed cost and only inserts a comment as advice. | [FEATURES.md](FEATURES.md#perf-analyzer-analyzer--perf) |
| **Scope** | Where to count: `buffer` (default), `line`, `cfile`, `path` (the directory of the current file) or `cwd`. It does not change where a suggestion is inserted. | [commands.md](commands.md#scopes) |
| **Suggestion float** | The window that lists the suggestions, to insert, copy or ignore them. | [commands.md](commands.md#float-window-keymaps) |
| **Replace mode** (`-r`) | Accepting a suggestion also rewrites the chain to the alias in the current buffer, through `:Replace`. Lua and Python suggestions only. | [commands.md](commands.md#replace-mode) |
| **Ignore** (`Backspace`, `U`) | Hides a suggestion for this buffer in this session; `U` brings all back. | [FEATURES.md](FEATURES.md#per-buffer-ignore) |
| **Blacklist** | Prefixes that are never suggested: `vim.fn` also blocks `vim.fn.expand`. | [FEATURES.md](FEATURES.md#prefix-blacklist) |
| **Custom aliases** (`custom_aliases`) | The map from a chain to the name you want for it; built-in entries cover common chains. | [FEATURES.md](FEATURES.md#custom-alias-map) |
| **Statusline component** | A string with the number of open suggestions for the buffer, empty when there is nothing. | [statusline.md](statusline.md) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Tree-sitter** | The parser behind the `treesitter` analyzer. It reads a live buffer, so that analyzer works in the `buffer` scope only. | [commands.md](commands.md#scopes) |
| **`<cfile>`** | The file name under the cursor; the `cfile` scope scans that file. | [`:help <cfile>`](https://neovim.io/doc/user/cmdline/#%3Ccfile%3E) |
| **Health check** | `:checkhealth recommender`: dependencies, parser and rejected `setup()` options. | [troubleshooting.md](troubleshooting.md) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **replacer.nvim** | Optional: provides the `:Replace` command that replace mode uses. | [replacer.nvim](https://github.com/WKDSteve/replacer.nvim) |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Required: its `ui.kit` draws the suggestion float. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
