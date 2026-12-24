# embark.nvim

Emacs [embark](https://github.com/oantolin/embark) for Neovim: press one key on the thing under the cursor, a picker item or a file explorer entry, and choose what to do with it.

![Acting on a path and a word under the cursor](demo/point.gif)

<details>
<summary>In a picker, and in a file explorer</summary>

Turn a file search into a grep with the same query, then export the results:

![Acting on a picker item](demo/picker.gif)

Rename across files, like wgrep in Emacs: export grep results to quickfix, edit them there, and `:w` writes every file. Editing the list needs [quicker.nvim](https://github.com/stevearc/quicker.nvim):

![Editing grep results in the quickfix list](demo/wgrep.gif)

Open two selected files side by side:

![Acting on file explorer entries](demo/files.gif)

</details>

The core draws nothing. Menus, notifications and pickers come from an adapter: [snacks.nvim](https://github.com/folke/snacks.nvim), [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim), [fzf-lua](https://github.com/ibhagwan/fzf-lua), plain `vim.ui.select` (the default, no dependencies), or your own.

Not related to the [Embark color scheme](https://github.com/embark-theme/vim). Its Lua port `sthendev/embark.nvim` also provides `require("embark")`, so the two cannot be installed together.

## Setup

Needs Neovim 0.11+. No keymaps are defined for you. With lazy.nvim:

```lua
{
  "kouovo/embark.nvim",
  lazy = false,
  config = function()
    require("embark").setup({
      adapter = "snacks",
      explorer = "mini-files",
      extensions = { require("embark.contrib.gitsigns")() },
    })
    vim.keymap.set({ "n", "x" }, "<C-.>", require("embark").act_at_point)
    vim.keymap.set({ "n", "x" }, "<M-.>", require("embark").dwim)
  end,
}
```

| Function | Use it from |
| --- | --- |
| `act_at_point()` | a buffer, in normal or visual mode |
| `dwim()` | same, but runs the default action without a menu |
| `act(picker, item)` | a picker action; acts on all marked items if there are any |
| `files(refresh?)` | a mapping in the file explorer, in normal or visual mode |
| `collections()` | anywhere: reopen a result list saved with `C` in a picker's menu |

### Acting in a picker

Set `adapter` to your picker and give it a key.

snacks.nvim (`adapter = "snacks"`):

```lua
picker = {
  actions = { embark = function(picker, item) require("embark").act(picker, item) end },
  win = { input = { keys = { ["<c-.>"] = { "embark", mode = { "n", "i" } } } } },
}
```

telescope.nvim (`adapter = "telescope"`):

```lua
local embark = require("embark.adapters.telescope").action
require("telescope").setup({
  defaults = { mappings = { i = { ["<C-.>"] = embark }, n = { ["<C-.>"] = embark } } },
})
```

fzf-lua (`adapter = "fzf-lua"`). The key is an fzf key name, and fzf has none for `<C-.>`. Acting on all results needs fzf 0.63+:

```lua
require("fzf-lua").setup({
  defaults = { actions = { ["alt-."] = require("embark.adapters.fzf-lua").action } },
})
```

telescope and fzf-lua show one picker at a time, so their menu is a plain floating window (`adapter = "float"` uses it without a picker). There, only single-key actions run by their key.

## Options

Everything is optional.

| Option | Meaning |
| --- | --- |
| `adapter` | `"vim_select"` (default), `"snacks"`, `"telescope"`, `"fzf-lua"`, `"float"`, or an adapter table |
| `explorer` | `"mini-files"` or an explorer table |
| `extensions` | list of extensions, such as the ones below |
| `prompter` | how a menu starts. `"keys"` (default): an action's key runs it, `/` searches by name. `"search"`: type to filter, `<Esc>` for keys. The same choice as Emacs' `embark-prompter`; `vim_select` ignores it |
| `collect.max` | how many collections to keep (default 20) |
| `targets` `selection` `point` `picker` `files` `become` | your own entries, see below |

Bundled extensions, each `require("embark.contrib.<name>")(opts)`:

| Name | Adds |
| --- | --- |
| `obsidian` | wiki links, backlinks, open in the app; `opts.vault` is required |
| `web_search` | search the web; `opts.url` is required, e.g. `"https://duckduckgo.com/?q="` |
| `gitsigns` | hunk actions and blame |
| `gitbrowse` | open or copy the GitHub link of the line (uses snacks.nvim) |
| `dap` | breakpoints; evaluate through nvim-dap-view |
| `sidekick` `multicursor` `flash` | actions of those plugins |

## Adding actions

```lua
require("embark").register_point({
  name = "jira",
  match = function(ctx) return ctx.word:match("^PROJ") end,
  acts = function(add, ctx)
    add("j", "Open in Jira", function()
      vim.ui.open("https://jira.example.com/browse/" .. ctx.word)
    end)
  end,
})
```

`register_selection`, `register_picker` and `register_files` take the same shape. `register_target` teaches embark to recognize something new under the cursor, and `register_become` adds a picker to switch to. The same entries can be passed to `setup()`. Calling `setup()` again drops registered entries.

Providers run in ascending `order` (default 50, built-ins from 100). The first one to claim a key wins, so your actions beat the built-in ones. Reusing a `name` replaces that provider.

The fields of every `ctx` are in [`types.lua`](lua/embark/types.lua).

## Adapter contract

An adapter is a table. Any field you leave out falls back to [`adapters/vim_select.lua`](lua/embark/adapters/vim_select.lua), the reference implementation.

| Field | Contract |
| --- | --- |
| `menu(req, on_choice)` | show `req.actions`; call `on_choice(action)`, or `on_choice(nil)` on cancel. Never skip the cancel call: it restores the window. `req.prompter` is the `prompter` option. Use `req.select` in place of `vim.ui.select` when it is set |
| `select(items, opts, on_choice)` | like `vim.ui.select` |
| `notify(msg, level)`, `copy(text)`, `confirm(msg)` | `confirm` returns a boolean |
| `delete_buffer(buf)`, `rename_file(from, to, on_done)` | `on_done(ok)` |
| `finder` | `grep`, `grep_word`, `files`, `lines`, `lsp` |
| `picker` | optional, enables `act()`: `wrap`, `open`, `open_collection` |
| `extension` | optional: actions that ship with the adapter |

A picker adapter that sets `kind` and `name` on its items can reuse the actions for buffers, commits, symbols and so on: `extension = { picker = require("embark.adapters.sources") }`.

An explorer has `open(dir)` and `session()`. Exact signatures are in [`types.lua`](lua/embark/types.lua); [`adapters/telescope.lua`](lua/embark/adapters/telescope.lua) and [`adapters/mini-files.lua`](lua/embark/adapters/mini-files.lua) are full examples.

## Development

```sh
make test
```

Adapter tests look for snacks.nvim, telescope.nvim (with plenary.nvim), fzf-lua and mini.files in `~/.local/share/nvim/lazy` (override with `PLUGINS=<dir>`) and are skipped when missing.

## License

[MIT](LICENSE)
