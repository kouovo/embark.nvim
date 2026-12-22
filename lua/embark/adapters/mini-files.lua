-- Explorer adapter for mini.files.

---@type embark.Explorer
local M = {}

function M.open(dir)
  require("mini.files").open(dir, false)
end

-- entries under the cursor / in the visual selection (which it ends)
local function entries(MiniFiles)
  local buf = vim.api.nvim_get_current_buf()
  local first, last = vim.fn.line("."), vim.fn.line(".")
  if vim.fn.mode():match("^[vV\22]") then
    first = vim.fn.line("v")
    if first > last then
      first, last = last, first
    end
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  end
  local ret = {}
  for lnum = first, last do
    local e = MiniFiles.get_fs_entry(buf, lnum)
    if e then
      ret[#ret + 1] = { path = e.path, name = e.name, is_dir = e.fs_type == "directory" }
    end
  end
  return ret
end

function M.session()
  local MiniFiles = require("mini.files")
  local state = MiniFiles.get_explorer_state()
  local explorer_win = vim.api.nvim_get_current_win()
  local target_win = state and state.target_window
  return {
    entries = entries(MiniFiles),
    enter = function()
      MiniFiles.go_in({ close_on_file = true })
    end,
    leave = function()
      MiniFiles.close()
      if target_win and vim.api.nvim_win_is_valid(target_win) then
        vim.api.nvim_set_current_win(target_win)
      end
    end,
    refresh = function()
      MiniFiles.synchronize()
    end,
    -- mini.files closes itself when focus leaves it, except during
    -- vim.ui.select (it wraps it while open), so the menu has to go through it
    select = vim.ui.select,
    hooks = {
      before = function()
        if vim.api.nvim_win_is_valid(explorer_win) then
          pcall(vim.api.nvim_set_current_win, explorer_win)
        end
      end,
      after = function() end,
    },
  }
end

return M
