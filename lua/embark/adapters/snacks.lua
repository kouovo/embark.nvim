-- Adapter for snacks.nvim: menu, finders and act-in-picker.
-- Relies on picker internals (see "Compat" comments); checked against snacks.nvim
-- e620d01 (2026-12-08). tests/adapter_spec.lua covers them.

---@type embark.Adapter
local adapter = {}

-- Compat: the snacks list window maps these multi-key sequences, so a menu
-- action on `g` or `z` would wait for 'timeoutlen'. Disabled in the menu.
local SHADOWED = { "gg", "zb", "zt", "zz" }

--- With the "keys" prompter the menu opens in the list: an action's key runs it
--- at once, `/` searches. With "search" it opens in the input (insert mode): type
--- to filter, <CR> runs the highlighted action. <Esc> in the search leaves insert
--- mode, where the keys work too and `/` searches again; <Esc> again cancels.
function adapter.menu(req, on_choice)
  local actions = {
    embark_search = function()
      vim.cmd("startinsert!")
    end,
  }
  local input_keys = { ["/"] = { "embark_search", mode = "n", desc = "Search actions" } }
  local list_keys = {}
  for _, key in ipairs(SHADOWED) do
    list_keys[key] = false
  end
  for i, a in ipairs(req.actions) do
    local name = "embark_" .. i
    actions[name] = function(menu)
      menu:close()
      vim.schedule(function()
        on_choice(a)
      end)
    end
    list_keys[a.key] = { name, mode = "n", desc = a.label }
    if a.key ~= "/" then
      input_keys[a.key] = { name, mode = "n", desc = a.label }
    end
  end
  local by_key = req.prompter == "keys"
  if by_key then
    -- A picker's input calls us from insert mode, which the list would inherit.
    -- Going back to that input re-enters insert mode by itself.
    vim.cmd.stopinsert()
  end
  -- Compat: `snacks` is an extension of vim.ui.select's opts that only Snacks'
  -- own implementation understands; others still show the list without the keys.
  local select = req.select or Snacks.picker.select
  select(req.actions, {
    prompt = req.prompt,
    format_item = function(a)
      return ("%-3s %s"):format(a.key, a.label)
    end,
    snacks = {
      focus = by_key and "list" or "input",
      actions = actions,
      win = { input = { keys = input_keys }, list = { keys = list_keys } },
    },
  }, function(choice)
    -- Compat: closing the menu from a key schedules on_choice(nil) before our
    -- action's callback; defer once more so the action wins.
    vim.schedule(function()
      on_choice(choice)
    end)
  end)
end

function adapter.select(items, opts, on_choice)
  Snacks.picker.select(items, opts, function(item)
    on_choice(item)
  end)
end

function adapter.delete_buffer(buf)
  Snacks.bufdelete({ buf = buf, force = true })
end

function adapter.rename_file(from, to, on_done)
  Snacks.rename.rename_file({
    from = from,
    to = to,
    on_rename = function(_, _, ok)
      on_done(ok)
    end,
  })
end

adapter.finder = {
  grep = function(opts)
    Snacks.picker.grep(opts)
  end,
  grep_word = function()
    Snacks.picker.grep_word()
  end,
  files = function(opts)
    Snacks.picker.files(opts)
  end,
  lines = function(pattern)
    Snacks.picker.lines({ pattern = pattern, layout = { preset = "vertico" } })
  end,
  lsp = function(kind)
    Snacks.picker["lsp_" .. kind]()
  end,
}

-- Compat: picker.opts.auto_close, picker.layout:is_hidden/toggle.
-- The menu may be a split (vertico layout), so focusing it would auto-close the
-- picker we act on. hold() disables auto_close while the menu is up; `before`
-- refocuses the picker and brings back its main-window preview (snacks hides it
-- when focus leaves and doesn't restore it for float inputs); `after` restores
-- auto_close. Holds nest: "Become" opens a second menu over the same picker.
local holds = setmetatable({}, { __mode = "k" })

---@param picker snacks.Picker
---@return embark.Hooks
local function hold(picker)
  local win = vim.api.nvim_get_current_win()
  local h = holds[picker]
  if not h then
    h = { n = 0, auto_close = picker.opts.auto_close, preview = not picker.layout:is_hidden("preview") }
    holds[picker] = h
  end
  h.n = h.n + 1
  picker.opts.auto_close = false
  local released = false
  return {
    before = function()
      if picker.closed then
        return
      end
      if vim.api.nvim_win_is_valid(win) then
        pcall(vim.api.nvim_set_current_win, win)
      end
      if h.preview and picker.layout:is_hidden("preview") then
        -- layout:toggle, not picker:toggle: the latter refocuses the picker
        -- later and would steal focus from a follow-up menu (become)
        picker.layout:toggle("preview", true)
      end
    end,
    after = function()
      if released then
        return
      end
      released = true
      h.n = h.n - 1
      if h.n == 0 then
        picker.opts.auto_close = h.auto_close
        holds[picker] = nil
      end
    end,
  }
end

local FILE_SOURCES = { files = true, recent = true, git_files = true, explorer = true }

-- what the items of a source are, and the raw field with their name
---@type { source: string, kind: embark.ItemKind, name?: fun(raw: table): string? }[] `source` is a Lua pattern
local KINDS = {
  { source = "^buffers$", kind = "buffer" },
  {
    source = "^git_log",
    kind = "commit",
    name = function(raw)
      return raw.commit
    end,
  },
  {
    source = "^git_branches$",
    kind = "branch",
    name = function(raw)
      return raw.branch
    end,
  },
  { source = "^git_status$", kind = "git_change" },
  {
    source = "^diagnostics",
    kind = "diagnostic",
    name = function(raw)
      return raw.item and raw.item.message
    end,
  },
  {
    source = "^lsp_.*symbols",
    kind = "symbol",
    name = function(raw)
      return raw.name
    end,
  },
  {
    source = "^help$",
    kind = "help",
    name = function(raw)
      return raw.tag
    end,
  },
  {
    source = "^keymaps$",
    kind = "keymap",
    name = function(raw)
      return raw.item and raw.item.lhs
    end,
  },
  { source = "^grep$", kind = "match" },
  { source = "^grep_word$", kind = "match" },
  { source = "^grep_buffers$", kind = "match" },
  { source = "^lines$", kind = "match" },
}

---@param source? string
---@param item snacks.picker.Item
---@return embark.ItemKind? kind, string? name
local function classify(source, item)
  for _, k in ipairs(KINDS) do
    if source and source:match(k.source) then
      local name = k.name and k.name(item)
      if k.name and not name then
        return nil -- e.g. a detached HEAD among the branches
      end
      return k.kind, name
    end
  end
end

---@param source? string
---@param item snacks.picker.Item
---@return embark.Item
local function normalize(source, item)
  local kind, name = classify(source, item)
  return {
    kind = kind,
    name = name,
    text = item.text or "",
    path = item.file and Snacks.picker.util.path(item) or nil,
    buf = item.buf,
    pos = item.pos,
    index = item.idx, -- set by the finder: position in the finder's result
    raw = item,
  }
end

adapter.picker = {
  ---@param picker snacks.Picker
  wrap = function(picker)
    local filter = picker:filter()
    local function to_item(raw)
      return normalize(picker.opts.source, raw)
    end
    return {
      raw = picker,
      source = picker.opts.source,
      query = vim.trim(filter.search) ~= "" and filter.search or filter.pattern,
      cwd = picker:cwd(),
      lists_files = FILE_SOURCES[picker.opts.source] or false,
      collection = picker.opts.embark_collection,
      normalize = to_item,
      selected = function()
        return vim.tbl_map(to_item, picker:selected({ fallback = true }))
      end,
      items = function()
        return picker:items()
      end,
      run = function(name)
        picker:action(name == "open" and "confirm" or name)
      end,
      close = function()
        picker:close()
      end,
      refresh = function()
        picker.list:set_selected()
        picker:find()
      end,
      hold = function()
        return hold(picker)
      end,
      -- Compat: picker.init_opts, the options the picker was opened with
      snapshot = function()
        return picker.init_opts or {}
      end,
    }
  end,

  open = function(source, opts)
    Snacks.picker[source]({ cwd = opts.cwd, [opts.live and "search" or "pattern"] = opts.query })
  end,

  open_collection = function(c)
    Snacks.picker.pick(vim.tbl_extend("force", {}, c.snapshot, {
      finder = function()
        return c.items
      end,
      live = false,
      search = "",
      pattern = "",
      title = ("Collect: %s (%d)"):format(c.title, #c.items),
      embark_collection = c,
    }))
  end,
}

adapter.extension = {
  picker = vim.list_extend({
    {
      name = "commit_browse",
      order = 110,
      match = function(ctx)
        return ctx.item.kind == "commit"
      end,
      acts = function(add, ctx)
        add("G", "Open commit on GitHub", function()
          Snacks.gitbrowse({ what = "commit", commit = ctx.item.name, cwd = ctx.picker.cwd })
        end)
      end,
    },
  }, require("embark.adapters.sources")),
  become = {
    { key = "f", source = "files" },
    { key = "g", source = "grep", live = true },
    { key = "b", source = "buffers" },
    { key = "r", source = "recent" },
    { key = "G", source = "git_files" },
    { key = "l", source = "lines" },
    { key = "o", source = "grep_buffers", live = true },
    { key = "s", source = "lsp_workspace_symbols", live = true },
    { key = "h", source = "help" },
  },
}

return adapter
