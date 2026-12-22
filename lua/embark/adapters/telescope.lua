-- Adapter for telescope.nvim: finders and act-in-picker.
-- Relies on picker internals (see "Compat" comments); checked against
-- telescope.nvim 1e1bab7 (2026-11-08). tests/adapter_spec.lua covers them.
--
-- The menu is not a telescope picker: telescope shows one picker at a time, so
-- opening a menu would close the picker we act on.

---@type embark.Adapter
local adapter = {}

adapter.menu = require("embark.adapters.float").menu

--- Act on the current entry. Use it as a mapping in telescope's setup.
---@param prompt_bufnr integer
function adapter.action(prompt_bufnr)
  require("embark").act(prompt_bufnr, require("telescope.actions.state").get_selected_entry())
end

---@param source string
---@param opts table
local function builtin(source, opts)
  require("telescope.builtin")[source](opts)
end

adapter.finder = {
  grep = function(opts)
    if opts.search then
      builtin("grep_string", {
        search = opts.search,
        use_regex = opts.regex ~= false,
        cwd = opts.cwd,
        search_dirs = opts.dirs,
      })
    else
      builtin("live_grep", { cwd = opts.cwd, search_dirs = opts.dirs })
    end
  end,
  grep_word = function(word)
    builtin("grep_string", { search = word, word_match = "-w" })
  end,
  files = function(opts)
    builtin("find_files", { cwd = opts.cwd })
  end,
  lines = function(pattern)
    builtin("current_buffer_fuzzy_find", { default_text = pattern })
  end,
  lsp = function(kind)
    builtin("lsp_" .. kind, {})
  end,
}

-- Compat: a telescope picker doesn't know which builtin opened it. All it has is
-- the title, so recognize the default ones.
local SOURCES = {
  ["Find Files"] = "find_files",
  ["Git Files"] = "git_files",
  ["Oldfiles"] = "oldfiles",
  ["Buffers"] = "buffers",
  ["Live Grep"] = "live_grep",
  ["Current Buffer Fuzzy"] = "current_buffer_fuzzy_find",
  ["Git Commits"] = "git_commits",
  ["Git BCommits"] = "git_bcommits",
  ["Git BCommits in range"] = "git_bcommits_range",
  ["Git Branches"] = "git_branches",
  ["Git Status"] = "git_status",
  ["Document Diagnostics"] = "diagnostics",
  ["Workspace Diagnostics"] = "diagnostics",
  ["LSP Document Symbols"] = "lsp_document_symbols",
  ["LSP Workspace Symbols"] = "lsp_workspace_symbols",
  ["LSP Dynamic Workspace Symbols"] = "lsp_dynamic_workspace_symbols",
  ["Help"] = "help_tags",
  ["Key Maps"] = "keymaps",
}

---@param title any `false` hides the title
---@return string?
local function source_of(title)
  if type(title) ~= "string" then
    return nil
  end
  -- titles changed in telescope's setup({ pickers = ... })
  for source, opts in pairs(require("telescope.config").pickers) do
    if opts.prompt_title == title then
      return source
    end
  end
  return SOURCES[title] or (vim.startswith(title, "Find Word (") and "grep_string" or nil)
end

local FILE_SOURCES = { find_files = true, git_files = true, oldfiles = true }

local function value(entry)
  return entry.value
end

local function symbol_name(entry)
  return entry.symbol_name
end

---@type table<string, { kind: embark.ItemKind, name?: fun(entry: table): string }>
local KINDS = {
  buffers = { kind = "buffer" },
  git_commits = { kind = "commit", name = value },
  git_bcommits = { kind = "commit", name = value },
  git_bcommits_range = { kind = "commit", name = value },
  git_branches = { kind = "branch", name = value },
  git_status = { kind = "git_change" },
  diagnostics = {
    kind = "diagnostic",
    name = function(entry)
      return entry.text
    end,
  },
  lsp_document_symbols = { kind = "symbol", name = symbol_name },
  lsp_workspace_symbols = { kind = "symbol", name = symbol_name },
  lsp_dynamic_workspace_symbols = { kind = "symbol", name = symbol_name },
  help_tags = {
    kind = "help",
    name = function(entry)
      return entry.ordinal
    end,
  },
  keymaps = {
    kind = "keymap",
    name = function(entry)
      return entry.lhs
    end,
  },
  live_grep = { kind = "match" },
  grep_string = { kind = "match" },
  current_buffer_fuzzy_find = { kind = "match" },
}

---@param entry table
---@param cwd string
---@return string? absolute path
local function path_of(entry, cwd)
  if entry.bufnr and vim.api.nvim_buf_is_valid(entry.bufnr) and vim.api.nvim_buf_get_name(entry.bufnr) == "" then
    return nil -- telescope calls it "[No Name]"
  end
  local path = entry.path or entry.filename
  if type(path) ~= "string" or path == "" or path:match("^%a[%w+.-]*://") then
    return nil
  end
  path = vim.fs.normalize(path)
  return path:sub(1, 1) == "/" and path or vim.fs.normalize(vim.fs.joinpath(entry.cwd or cwd, path))
end

---@param entry table
---@param source? string
---@param cwd string
---@return embark.Item
local function normalize(entry, source, cwd)
  local kind = KINDS[source] or {}
  return {
    kind = kind.kind,
    name = kind.name and kind.name(entry),
    text = type(entry.ordinal) == "string" and entry.ordinal or tostring(entry.value),
    path = path_of(entry, cwd),
    buf = entry.bufnr,
    pos = entry.lnum and { math.max(1, entry.lnum), math.max(0, (entry.col or 1) - 1) },
    index = entry.index, -- set by the finder: position in the finder's result
    raw = entry,
  }
end

-- embark's action names -> telescope's, run in order
local ACTIONS = {
  open = { "select_default" },
  split = { "select_horizontal" },
  vsplit = { "select_vertical" },
  tab = { "select_tab" },
  qflist = { "smart_send_to_qflist", "open_qflist" }, -- everything when nothing is marked, like snacks
  qflist_all = { "send_to_qflist", "open_qflist" },
  bufdelete = { "delete_buffer" },
  git_checkout = { "git_checkout" },
  git_branch_del = { "git_delete_branch" },
  git_stage = { "git_staging_toggle" },
}

local EDIT_COMMANDS = { open = "edit", split = "split", vsplit = "vsplit", tab = "tabedit" }

--- telescope opens only the current entry; open every marked file.
---@param command string
---@param items embark.Item[]
local function edit_all(command, items)
  for _, item in ipairs(items) do
    vim.cmd[command](vim.fn.fnameescape(item.path))
    if item.pos then
      pcall(vim.api.nvim_win_set_cursor, 0, item.pos)
    end
  end
end

---@param entries table[]
local function static_finder(entries)
  return require("telescope.finders").new_table({
    results = entries,
    entry_maker = function(entry)
      return entry
    end,
  })
end

adapter.picker = {
  ---@param prompt_bufnr integer
  wrap = function(prompt_bufnr)
    local actions = require("telescope.actions")
    local picker = require("telescope.actions.state").get_current_picker(prompt_bufnr)
    local restored = picker.embark -- set by open_collection
    local source
    if restored then
      source = restored.source
    else
      source = source_of(picker.prompt_title)
    end
    local cwd = vim.fs.abspath(vim.fs.normalize(picker.cwd or vim.fn.getcwd()))

    local function to_item(entry)
      return normalize(entry, source, cwd)
    end
    local function selected()
      local marked = picker:get_multi_selection()
      return vim.tbl_map(to_item, #marked > 0 and marked or { picker:get_selection() })
    end
    local function restore_files()
      local paths = vim.tbl_map(function(item)
        return item.path
      end, selected())
      if #paths == 0 or not require("embark.ui").confirm("Discard changes to " .. table.concat(paths, ", ") .. "?") then
        return
      end
      actions.close(prompt_bufnr)
      local args = vim.list_extend({ "restore", "--staged", "--worktree", "--" }, paths)
      require("embark.util").git(args, cwd, "Restored " .. #paths .. " file(s)")
    end

    return {
      raw = picker,
      source = source,
      query = picker:_get_prompt(), -- Compat
      cwd = cwd,
      lists_files = FILE_SOURCES[source] or false,
      collection = restored and restored.collection,
      normalize = to_item,
      selected = selected,
      -- telescope keeps only the best 250 matches
      items = function()
        local entries = {}
        for entry in picker.manager:iter() do
          entries[#entries + 1] = entry
        end
        return entries
      end,
      run = function(name)
        if name == "git_restore" then
          return restore_files()
        end
        local items = selected()
        local all_files = vim.iter(items):all(function(item)
          return item.path ~= nil
        end)
        if EDIT_COMMANDS[name] and #items > 1 and all_files then
          actions.close(prompt_bufnr)
          return edit_all(EDIT_COMMANDS[name], items)
        end
        for _, action in ipairs(ACTIONS[name] or { name }) do
          actions[action](prompt_bufnr)
        end
      end,
      close = function()
        actions.close(prompt_bufnr)
      end,
      -- Compat: finder.results. A finder doesn't run its command twice, so drop
      -- the files that are gone from what it found.
      refresh = function()
        local entries = restored and restored.collection.items
          or vim.tbl_filter(function(entry)
            local path = path_of(entry, cwd)
            return not path or vim.uv.fs_lstat(path) ~= nil
          end, picker.finder.results or {})
        picker:refresh(static_finder(entries), { reset_prompt = false })
      end,
      -- the menu doesn't take focus, so there is nothing to keep open
      hold = function()
        return { before = function() end, after = function() end }
      end,
      snapshot = function()
        return { picker = picker, source = source }
      end,
    }
  end,

  open = function(source, opts)
    builtin(source, { cwd = opts.cwd, default_text = opts.query })
  end,

  -- Compat: all_previewers, attach_mappings of the picker that was collected
  open_collection = function(c)
    local origin = c.snapshot.picker
    local picker = require("telescope.pickers").new({}, {
      prompt_title = ("Collect: %s (%d)"):format(c.title, #c.items),
      finder = static_finder(c.items),
      sorter = require("telescope.config").values.generic_sorter({}),
      previewer = origin.all_previewers,
      attach_mappings = origin.attach_mappings,
      cwd = origin.cwd,
    })
    picker.embark = { source = c.snapshot.source, collection = c }
    picker:find()
  end,
}

adapter.extension = {
  picker = require("embark.adapters.sources"),
  become = {
    { key = "f", source = "find_files" },
    { key = "g", source = "live_grep", live = true },
    { key = "b", source = "buffers" },
    { key = "r", source = "oldfiles" },
    { key = "G", source = "git_files" },
    { key = "l", source = "current_buffer_fuzzy_find" },
    { key = "s", source = "lsp_dynamic_workspace_symbols", live = true },
    { key = "h", source = "help_tags" },
  },
}

return adapter
