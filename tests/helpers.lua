local M = {}

function M.eq(expected, actual, what)
  if not vim.deep_equal(expected, actual) then
    error(("%s\nexpected: %s\nactual:   %s"):format(what or "", vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

--- Wait up to 3 s for `cond`, then fail.
function M.wait(what, cond)
  if not vim.wait(3000, cond, 10) then
    error("timed out waiting for " .. what, 2)
  end
end

--- Create files in a fresh directory. Returns its path.
---@param files table<string, string>
function M.tmpdir(files)
  local dir = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/embark" .. vim.uv.hrtime()
  vim.fn.mkdir(dir, "p")
  for name, content in pairs(files) do
    local path = vim.fs.joinpath(dir, name)
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(vim.split(content, "\n"), path)
  end
  return dir
end

--- Show `lines` in a new buffer with the cursor at 1-based row, 0-based col.
function M.buffer(lines, row, col)
  vim.cmd.enew()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { row, col })
  vim.bo.modified = false
end

--- A second Neovim with a real input loop: feedkeys() always ends in normal mode.
--- It has the same runtimepath and runs `init` with `...` bound to the extra arguments.
---@param init string Lua code
function M.child(init, ...)
  local job = vim.fn.jobstart({ vim.v.progpath, "--clean", "--embed", "--headless" }, { rpc = true })
  local child = {}
  function child.lua(code, ...)
    return vim.rpcrequest(job, "nvim_exec_lua", code, { ... })
  end
  --- Wait until `code` returns true.
  function child.wait(what, code, ...)
    local args = { ... }
    M.wait(what, function()
      return child.lua(code, unpack(args)) == true -- a nil arrives as vim.NIL, which is truthy
    end)
  end
  function child.input(keys)
    vim.rpcrequest(job, "nvim_input", keys)
  end
  function child.stop()
    vim.fn.jobstop(job)
  end
  child.lua("vim.o.rtp = ...; vim.o.columns, vim.o.lines = 120, 40", vim.o.rtp)
  child.lua(init, ...)
  return child
end

--- Adapter that records everything. `fake.pick = key` chooses that action in
--- the next menu; otherwise menus are cancelled.
function M.fake_adapter()
  local fake = { log = {}, menus = {}, pick = nil }
  local function record(name)
    return function(...)
      fake.log[#fake.log + 1] = { name, ... }
    end
  end
  function fake.menu(req, on_choice)
    fake.menus[#fake.menus + 1] = req
    local key = fake.pick
    fake.pick = nil
    for _, a in ipairs(req.actions) do
      if a.key == key then
        return on_choice(a)
      end
    end
    assert(key == nil, "no action for key " .. tostring(key))
    on_choice(nil)
  end
  function fake.select(items, _, on_choice)
    on_choice(items[1])
  end
  fake.notify = record("notify")
  fake.copy = record("copy")
  fake.confirm = function()
    return true
  end
  fake.finder = {}
  for _, name in ipairs({ "grep", "grep_word", "files", "lines", "lsp" }) do
    fake.finder[name] = record(name)
  end
  fake.picker = {
    wrap = function(raw)
      return raw
    end,
    open = record("open"),
    open_collection = record("open_collection"),
  }
  return fake
end

--- Picker handle over raw items { text, path }, for the fake adapter.
function M.fake_picker(items, opts)
  local p = vim.tbl_extend("force", { source = "files", query = "q", cwd = "/", lists_files = true }, opts or {})
  p.calls = {}
  for _, name in ipairs({ "close", "refresh", "run" }) do
    p[name] = function(arg)
      p.calls[#p.calls + 1] = arg and (name .. ":" .. arg) or name
    end
  end
  p.normalize = function(raw)
    return { text = raw.text, path = raw.path, index = vim.fn.index(items, raw) + 1, raw = raw }
  end
  p.selected = function()
    return vim.tbl_map(p.normalize, p.marked or { items[1] })
  end
  p.items = function()
    return items
  end
  p.snapshot = function()
    return "snapshot"
  end
  p.hold = function()
    p.held = true
    return {
      before = function() end,
      after = function()
        p.held = false
      end,
    }
  end
  return p
end

function M.keys(menu)
  return vim.tbl_map(function(a)
    return a.key
  end, menu.actions)
end

function M.find(list, name)
  for _, entry in ipairs(list) do
    if entry[1] == name then
      return entry
    end
  end
end

return M
