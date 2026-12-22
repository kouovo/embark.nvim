-- What actions use to talk to the user. Everything visible goes through the adapter.
local config = require("embark.config")

local M = {}

---@param level? integer vim.log.levels
function M.notify(msg, level)
  config.adapter.notify(msg, level or vim.log.levels.INFO)
end

function M.copy(text)
  config.adapter.copy(text)
  M.notify("Copied: " .. text)
end

---@return boolean
function M.confirm(msg)
  return config.adapter.confirm(msg)
end

--- Search commands of the adapter (grep, files, lines, lsp).
---@return embark.Finder
function M.finder()
  return config.adapter.finder
end

--- Hooks for acting on a normal buffer: a menu split shrinks the window (moving
--- the cursor with splitkeep=screen, scrolling otherwise), so restore the window
--- and view before the action runs (actions like rename use the cursor) or on cancel.
---@param reselect? boolean re-select the visual selection on cancel
---@return embark.Hooks
function M.keep_view(reselect)
  local win, view = vim.api.nvim_get_current_win(), vim.fn.winsaveview()
  return {
    before = function(cancel)
      if not vim.api.nvim_win_is_valid(win) then
        return
      end
      vim.api.nvim_set_current_win(win)
      vim.fn.winrestview(view)
      if cancel and reselect then
        vim.cmd("normal! gv")
      end
    end,
    after = function() end,
  }
end

--- Show an action menu and run the choice. An empty menu only notifies.
---@param prompt string
---@param acts embark.Action[]
---@param opts { hooks: embark.Hooks, select?: function }
function M.menu(prompt, acts, opts)
  local hooks = opts.hooks
  if #acts == 0 then
    hooks.after()
    return M.notify("Nothing to act on")
  end
  local done = false
  local req = { prompt = prompt, actions = acts, prompter = config.prompter, select = opts.select }
  config.adapter.menu(req, function(action)
    if done then
      return
    end
    done = true
    hooks.before(action == nil)
    local ok, err = true, nil
    if action then
      ok, err = pcall(action.fn)
    end
    hooks.after()
    if not ok then
      M.notify(tostring(err), vim.log.levels.ERROR)
    end
  end)
end

return M
