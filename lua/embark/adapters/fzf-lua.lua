-- Adapter for fzf-lua: finders and act-in-picker. Needs fzf 0.63+ to act on all
-- results. Relies on fzf-lua internals (see "Compat" comments); checked against
-- fzf-lua eabc396 (2026-12-14). tests/adapter_spec.lua covers them.
--
-- fzf only tells us about its list when it runs an action, so `action` below
-- takes a snapshot of it: the embark.fzf.List that act() gets as its picker.
-- The menu is not an fzf window: fzf-lua shows one at a time, so opening a menu
-- would end the picker we act on.

---@type embark.Adapter
local adapter = {}

adapter.menu = require("embark.adapters.float").menu

---@class embark.fzf.List
---@field opts table options of the fzf-lua picker
---@field query string
---@field selected embark.fzf.Line[] marked lines, or just the current one
---@field all? embark.fzf.Line[] all matching lines; nil when fzf is too old to tell

---@class embark.fzf.Line
---@field text string
---@field index integer 1-based position in fzf's input

--- Lines of a temporary file fzf wrote for a placeholder. An fzf that doesn't
--- know the placeholder passes it on as is.
---@param path string
---@return string[]?
local function read_lines(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()
  return vim.split(content, "\n", { trimempty = true })
end

---@param text_path string
---@param index_path string file with 0-based positions
---@return embark.fzf.Line[]?
local function read_list(text_path, index_path)
  local texts, indexes = read_lines(text_path), read_lines(index_path)
  if not texts or not indexes then
    return nil
  end
  local lines = {}
  for i, text in ipairs(texts) do
    lines[i] = { text = text, index = (tonumber(indexes[i]) or i - 1) + 1 }
  end
  return lines
end

-- fzf removes the files when the command returns, so read them right away
local FIELDS = "{+f} {+nf} {*f} {*nf} {n} {q}"

--- Act on the current line. Use it as an fzf-lua action, for example
--- `defaults = { actions = { ["alt-."] = require("embark.adapters.fzf-lua").action } }`.
adapter.action = {
  field_index = FIELDS,
  exec_silent = true, -- keeps fzf running
  desc = "embark",
  fn = function(fields, opts)
    local selected = read_list(fields[1], fields[2]) or {}
    local all = read_list(fields[3], fields[4])
    local current = tonumber(fields[5])
    if not current then
      return -- no match
    end
    ---@type embark.fzf.List
    local list = { opts = opts, query = fields[6] or "", selected = selected, all = all }
    local item = selected[1]
    for _, line in ipairs(selected) do
      if line.index == current + 1 then
        item = line
      end
    end
    -- fzf waits for this function to return
    vim.schedule(function()
      require("embark").act(list, item)
    end)
  end,
}

---@param source string
---@param opts table
local function provider(source, opts)
  require("fzf-lua")[source](opts)
end

adapter.finder = {
  grep = function(opts)
    if opts.search then
      provider("grep", {
        search = opts.search,
        no_esc = opts.regex ~= false,
        cwd = opts.cwd,
        search_paths = opts.dirs,
      })
    else
      provider("live_grep", { cwd = opts.cwd, search_paths = opts.dirs })
    end
  end,
  grep_word = function()
    provider("grep_cword", {})
  end,
  files = function(opts)
    provider("files", { cwd = opts.cwd })
  end,
  lines = function(pattern)
    provider("blines", { query = pattern })
  end,
  lsp = function(kind)
    provider(kind == "type_definitions" and "lsp_typedefs" or "lsp_" .. kind, {})
  end,
}

local FILE_SOURCES = { files = true, git_files = true, oldfiles = true, history = true }

local function first_word(text)
  return text:match("^%s*(%S+)")
end

---@param text string
---@return string? nil for a detached HEAD
local function branch_name(text)
  local name = text:match("^[%s%*+]*(%S+)")
  return name and name:sub(1, 1) ~= "(" and (name:gsub("^remotes/", "")) or nil
end

local COMMIT = {
  kind = "commit",
  name = function(text)
    return text:match("%x%x%x%x%x%x%x+")
  end,
}
local SYMBOL, DIAGNOSTIC, MATCH = { kind = "symbol" }, { kind = "diagnostic" }, { kind = "match" }
local HELP = { kind = "help", name = first_word }

---@type table<string, { kind: embark.ItemKind, name?: fun(text: string): string? }>
local KINDS = {
  buffers = { kind = "buffer" },
  git_commits = COMMIT,
  git_bcommits = COMMIT,
  git_branches = { kind = "branch", name = branch_name },
  git_status = { kind = "git_change" },
  diagnostics_document = DIAGNOSTIC,
  diagnostics_workspace = DIAGNOSTIC,
  lsp_document_diagnostics = DIAGNOSTIC,
  lsp_workspace_diagnostics = DIAGNOSTIC,
  lsp_document_symbols = SYMBOL,
  lsp_workspace_symbols = SYMBOL,
  lsp_live_workspace_symbols = SYMBOL,
  helptags = HELP,
  help_tags = HELP,
  live_grep = MATCH,
  live_grep_native = MATCH,
  grep = MATCH,
  grep_cword = MATCH,
  grep_cWORD = MATCH,
  grep_visual = MATCH,
  grep_project = MATCH,
  grep_curbuf = MATCH,
  lgrep_curbuf = MATCH,
  lines = MATCH,
  blines = MATCH,
}

-- kinds whose lines hold no file
local NO_FILE = { commit = true, branch = true, help = true }

---@param line embark.fzf.Line
---@param source? string
---@param opts table options of the fzf-lua picker
---@param cwd string
---@return embark.Item
local function normalize(line, source, opts, cwd)
  local kind = KINDS[source] or {}
  local name = kind.name and kind.name(line.text)
  local item = {
    kind = (not kind.name or name) and kind.kind or nil,
    name = name,
    text = line.text,
    index = line.index,
    raw = line,
  }
  if NO_FILE[kind.kind] then
    return item
  end
  local ok, entry = pcall(require("fzf-lua.path").entry_to_file, line.text, opts)
  if not ok then
    return item -- not a list of files
  end
  local path = entry.path and vim.fs.abspath(vim.fs.normalize(entry.path))
  -- any line parses as some path, so check
  if path and vim.uv.fs_stat(path) then
    item.path = path
    -- without icons, and as short as fzf shows it
    local relative = entry.stripped:gsub("^" .. vim.pesc(cwd) .. "/", "")
    item.text = line.text:find(relative, 1, true) and relative or entry.stripped
  end
  item.buf = entry.bufnr
  if (item.path or item.buf) and (entry.line or 0) > 0 then
    item.pos = { entry.line, math.max(0, (entry.col or 1) - 1) }
  end
  return item
end

---@param lines embark.fzf.Line[]
---@return string[]
local function texts(lines)
  return vim.tbl_map(function(line)
    return line.text
  end, lines)
end

-- Leave the picker but keep its fzf process, so `:FzfLua resume` returns to this
-- very state; the next picker ends it. Compat: the context remembers the window
-- and buffer the picker was opened from, and fzf-lua clears it when fzf exits.
local function hide()
  require("fzf-lua").hide()
  require("fzf-lua.utils").clear_CTX()
end

--- Start a picker over, listing its contents anew.
--- Compat: what fzf_resume() does when there is no hidden picker to show.
---@param list embark.fzf.List
local function restart(list)
  list.opts.query = list.query
  require("fzf-lua.core").fzf_wrap(list.opts._contents, list.opts)
end

-- embark's action names -> fzf-lua's; `stay` returns to the picker
local ACTIONS = {
  split = { name = "file_split" },
  vsplit = { name = "file_vsplit" },
  tab = { name = "file_tabedit" },
  qflist = { name = "file_sel_to_qf" },
  bufdelete = { name = "buf_del", stay = true },
  git_branch_del = { name = "git_branch_del", stay = true },
  git_stage = { name = "git_stage_unstage", stay = true },
  git_restore = { name = "git_reset", stay = true },
}

---@param action any fzf-lua accepts a function, { fn = function } or a list of functions
---@param lines string[]
---@param opts table
local function call_action(action, lines, opts)
  if type(action) == "function" then
    return action(lines, opts)
  end
  if type(action) == "table" and action.fn then
    return action.fn(lines, opts)
  end
  for _, fn in ipairs(action or {}) do
    fn(lines, opts)
  end
end

adapter.picker = {
  ---@param list embark.fzf.List
  wrap = function(list)
    local opts = list.opts
    local restored = opts.embark -- set by open_collection
    -- Compat: __INFO.cmd, the name the picker was called by
    local source = restored and restored.source or (opts.__INFO and opts.__INFO.cmd)
    local cwd = vim.fs.abspath(vim.fs.normalize(opts.cwd or vim.fn.getcwd()))

    local function to_item(line)
      return normalize(line, source, opts, cwd)
    end
    local function all()
      return assert(list.all, "Acting on all results needs fzf 0.63 or later")
    end
    return {
      raw = list,
      source = source,
      query = list.query,
      cwd = cwd,
      lists_files = FILE_SOURCES[source] or false,
      collection = restored and restored.collection,
      normalize = to_item,
      selected = function()
        return vim.tbl_map(to_item, list.selected)
      end,
      items = all,
      run = function(name)
        local actions = require("fzf-lua.actions")
        if name == "open" then
          hide()
          return call_action(opts.actions.enter or opts.actions.default, texts(list.selected), opts)
        elseif name == "qflist_all" then
          local lines = texts(all())
          hide()
          return actions.file_sel_to_qf(lines, opts)
        elseif name == "git_checkout" then
          hide()
          local checkout = KINDS[source].kind == "branch" and actions.git_switch or actions.git_checkout
          return checkout(texts(list.selected), opts)
        end
        local action = ACTIONS[name] or { name = name }
        local function act()
          actions[action.name](texts(list.selected), opts)
        end
        -- hidden first even to stay: deleting the buffer behind the picker would
        -- end terminal mode
        hide()
        act()
        if action.stay then
          restart(list)
        end
      end,
      close = hide,
      refresh = function()
        hide()
        restart(list)
      end,
      -- the menu doesn't take focus, so there is nothing to keep open
      hold = function()
        return { before = function() end, after = function() end }
      end,
      snapshot = function()
        return { opts = opts, source = source }
      end,
    }
  end,

  open = function(source, opts)
    provider(source, { cwd = opts.cwd, [opts.live and "search" or "query"] = opts.query })
  end,

  open_collection = function(c)
    local origin = c.snapshot.opts
    require("fzf-lua.core").fzf_exec(function(add)
      for _, line in ipairs(c.items) do
        add(line.text)
      end
      add(nil)
    end, {
      winopts = { title = (" Collect: %s (%d) "):format(c.title, #c.items) },
      -- what it takes to read, preview and open the lines like the original
      cwd = origin.cwd,
      previewer = origin.previewer,
      actions = vim.deepcopy(origin.actions),
      _fmt = origin._fmt,
      fzf_opts = { ["--multi"] = true },
      embark = { source = c.snapshot.source, collection = c },
    })
  end,
}

adapter.extension = {
  picker = require("embark.adapters.sources"),
  become = {
    { key = "f", source = "files" },
    { key = "g", source = "live_grep", live = true },
    { key = "b", source = "buffers" },
    { key = "r", source = "oldfiles" },
    { key = "G", source = "git_files" },
    { key = "l", source = "blines" },
    { key = "s", source = "lsp_live_workspace_symbols", live = true },
    { key = "h", source = "helptags" },
  },
}

return adapter
