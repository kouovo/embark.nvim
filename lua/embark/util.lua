-- Editor helpers shared by actions.
local config = require("embark.config")
local ui = require("embark.ui")

local M = {}

function M.is_visual()
  return vim.fn.mode():match("^[vV\22]") ~= nil
end

--- Leave visual mode (sets '< and '>).
function M.exit_visual()
  vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
end

--- Text around the cursor in the current line that matches a Lua pattern.
---@return string?
function M.match_at_cursor(pattern)
  local line, col = vim.api.nvim_get_current_line(), vim.fn.col(".")
  local init = 1
  while true do
    local s, e = line:find(pattern, init)
    if not s then
      return nil
    end
    if col >= s and col <= e then
      return line:sub(s, e)
    end
    init = math.max(e, s) + 1
  end
end

--- Edit a file, or open a directory in the explorer.
function M.open_path(path, is_dir)
  if is_dir and config.explorer then
    config.explorer.open(path)
  else
    vim.cmd.edit(vim.fn.fnameescape(path))
  end
end

--- Jump to a picker item in the current window.
---@param item embark.Item
function M.goto_item(item)
  if item.buf and vim.api.nvim_buf_is_valid(item.buf) then
    vim.api.nvim_set_current_buf(item.buf)
  elseif item.path then
    vim.cmd.edit(vim.fn.fnameescape(item.path))
  end
  if item.pos then
    pcall(vim.api.nvim_win_set_cursor, 0, item.pos)
  end
end

--- Emacs other-window: focus another normal window in this tab (the previous
--- one if possible), splitting when the current window is the only one.
function M.other_window()
  local cur = vim.api.nvim_get_current_win()
  local wins = vim.api.nvim_tabpage_list_wins(0)
  table.insert(wins, 1, vim.fn.win_getid(vim.fn.winnr("#")))
  for _, w in ipairs(wins) do
    if w ~= 0 and w ~= cur and vim.api.nvim_win_get_config(w).relative == "" then
      return vim.api.nvim_set_current_win(w)
    end
  end
  vim.cmd.vsplit()
end

function M.relative(path)
  return vim.fn.fnamemodify(path, ":~:.")
end

function M.insert(text)
  vim.api.nvim_put({ text }, "c", true, true)
end

--- Drop the buffer of a deleted file. Compares full names: bufnr(path) would
--- also match a buffer whose name merely contains `path`.
function M.forget_file(path)
  path = vim.fs.normalize(path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.fs.normalize(vim.api.nvim_buf_get_name(buf)) == path then
      config.adapter.delete_buffer(buf)
    end
  end
end

--- Run `git args...` asynchronously and report the result.
---@param args string[]
function M.git(args, cwd, ok_msg)
  vim.system(
    vim.list_extend({ "git" }, args),
    { cwd = cwd, text = true },
    vim.schedule_wrap(function(r)
      if r.code == 0 then
        ui.notify(ok_msg)
      else
        ui.notify(vim.trim(r.stderr ~= "" and r.stderr or r.stdout), vim.log.levels.ERROR)
      end
    end)
  )
end

return M
