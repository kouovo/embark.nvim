-- Reference adapter: stock Neovim only (vim.ui.select, vim.fn, quickfix).
-- Other adapters inherit every field they don't define from this one.
---@type embark.Adapter
local adapter = {}

function adapter.menu(req, on_choice)
  local select = req.select or vim.ui.select
  select(req.actions, {
    prompt = req.prompt,
    kind = "embark",
    format_item = function(a)
      return ("%-3s %s"):format(a.key, a.label)
    end,
  }, function(action)
    on_choice(action)
  end)
end

function adapter.select(items, opts, on_choice)
  vim.ui.select(items, opts, function(item)
    on_choice(item)
  end)
end

function adapter.notify(msg, level)
  vim.notify(msg, level, { title = "Embark" })
end

function adapter.copy(text)
  vim.fn.setreg("+", text)
end

function adapter.confirm(msg)
  return vim.fn.confirm(msg, "&Yes\n&No", 2) == 1
end

function adapter.delete_buffer(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
end

function adapter.rename_file(from, to, on_done)
  if vim.uv.fs_stat(to) then
    adapter.notify("Already exists: " .. to, vim.log.levels.ERROR)
    return on_done(false)
  end
  local ok, err = vim.uv.fs_rename(from, to)
  if not ok then
    adapter.notify("Rename failed: " .. err, vim.log.levels.ERROR)
    return on_done(false)
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) == from then
      vim.api.nvim_buf_set_name(buf, to)
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("silent! write!") -- otherwise the next :w fails with E13
      end)
    end
  end
  on_done(true)
end

--- Run ripgrep and hand its output lines to `on_lines`.
---@param args string[]
---@param cwd string
---@param on_lines fun(lines: string[])
local function rg(args, cwd, on_lines)
  if vim.fn.executable("rg") == 0 then
    return adapter.notify("ripgrep (rg) is not installed", vim.log.levels.ERROR)
  end
  vim.system(
    vim.list_extend({ "rg" }, args),
    { cwd = cwd, text = true },
    vim.schedule_wrap(function(r)
      if r.code > 1 then -- 1: no matches
        return adapter.notify("rg: " .. vim.trim(r.stderr), vim.log.levels.ERROR)
      end
      local lines = vim.split(r.stdout, "\n", { trimempty = true })
      if #lines == 0 then
        return adapter.notify("No matches", vim.log.levels.INFO)
      end
      on_lines(lines)
    end)
  )
end

local function grep_to_quickfix(flags, search, cwd, dirs)
  local args = vim.list_extend({ "--vimgrep", "--smart-case" }, flags)
  -- absolute search roots keep quickfix entries valid whatever the current directory is
  vim.list_extend(args, { "-e", search, "--" })
  vim.list_extend(args, dirs or { cwd })
  rg(args, cwd, function(lines)
    vim.fn.setqflist({}, " ", { title = "Grep: " .. search, lines = lines, efm = "%f:%l:%c:%m" })
    vim.cmd.copen()
  end)
end

adapter.finder = {
  grep = function(opts)
    local cwd = opts.cwd or vim.fn.getcwd()
    local flags = opts.regex == false and { "--fixed-strings" } or {}
    if opts.search then
      return grep_to_quickfix(flags, opts.search, cwd, opts.dirs)
    end
    vim.ui.input({ prompt = "Grep: " }, function(search)
      if search and search ~= "" then
        grep_to_quickfix(flags, search, cwd, opts.dirs)
      end
    end)
  end,
  grep_word = function(word)
    grep_to_quickfix({ "--fixed-strings", "--word-regexp" }, word, vim.fn.getcwd())
  end,
  files = function(opts)
    local cwd = opts.cwd or vim.fn.getcwd()
    rg({ "--files" }, cwd, function(files)
      vim.ui.select(files, { prompt = "Find file" }, function(file)
        if file then
          vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(cwd, file)))
        end
      end)
    end)
  end,
  lines = function(pattern)
    local buf, matches = vim.api.nvim_get_current_buf(), {}
    for lnum, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
      local col = line:find(pattern, 1, true)
      if col then
        matches[#matches + 1] = { bufnr = buf, lnum = lnum, col = col, text = line }
      end
    end
    vim.fn.setloclist(0, {}, " ", { title = "Occur: " .. pattern, items = matches })
    vim.cmd.lopen()
  end,
  lsp = function(kind)
    local request = {
      definitions = vim.lsp.buf.definition,
      references = vim.lsp.buf.references,
      implementations = vim.lsp.buf.implementation,
      type_definitions = vim.lsp.buf.type_definition,
    }
    request[kind]()
  end,
}

return adapter
