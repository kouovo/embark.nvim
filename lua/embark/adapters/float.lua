-- A menu in plain Neovim: a floating window that reads keys itself.
-- It never takes focus, so pickers and explorers that close when they lose it
-- (telescope, fzf-lua, mini.files) stay as they are underneath.
-- Use it alone with `adapter = "float"`, or as the `menu` of another adapter.
--
-- Only single-key actions can be run by their key; the others need <CR>.
local M = {}

---@class embark.float.State
---@field searching boolean typed characters go to `query`
---@field query string
---@field index integer selected row of the visible actions, 1-based

---@class embark.float.Result
---@field action? embark.Action nil: cancelled

local MOVES = {}
for lhs, delta in pairs({ ["<Down>"] = 1, ["<C-n>"] = 1, ["<C-j>"] = 1, ["<Up>"] = -1, ["<C-p>"] = -1, ["<C-k>"] = -1 }) do
  MOVES[vim.keycode(lhs)] = delta
end
local CR, ESC, CTRL_C = vim.keycode("<CR>"), vim.keycode("<Esc>"), vim.keycode("<C-c>")
local BACKSPACE = { [vim.keycode("<BS>")] = true, [vim.keycode("<C-h>")] = true }
local CTRL_U = vim.keycode("<C-u>")

--- Actions whose label matches the query, best match first.
---@param actions embark.Action[]
---@param query string
---@return embark.Action[]
function M.visible(actions, query)
  if query == "" then
    return actions
  end
  return vim.fn.matchfuzzy(actions, query, { key = "label" })
end

---@param s embark.float.State
---@param query string
---@return embark.float.State
local function search(s, query)
  return vim.tbl_extend("force", s, { searching = true, query = query, index = 1 })
end

--- What a key does to the menu. A result ends it.
---@param s embark.float.State
---@param key string as returned by getcharstr()
---@param actions embark.Action[]
---@return embark.float.State
---@return embark.float.Result?
function M.step(s, key, actions)
  local visible = M.visible(actions, s.query)
  if key == CTRL_C then
    return s, {}
  end
  if key == CR then
    local action = visible[s.index]
    return s, action and { action = action }
  end
  if MOVES[key] then
    local index = math.max(1, math.min(#visible, s.index + MOVES[key]))
    return vim.tbl_extend("force", s, { index = index })
  end
  if s.searching then
    if key == ESC then
      return vim.tbl_extend("force", s, { searching = false })
    elseif BACKSPACE[key] then
      return search(s, vim.fn.strcharpart(s.query, 0, vim.fn.strchars(s.query) - 1))
    elseif key == CTRL_U then
      return search(s, "")
    elseif vim.fn.strtrans(key) == key then -- printable
      return search(s, s.query .. key)
    end
    return s
  end
  if key == ESC then
    return s, {}
  end
  for _, action in ipairs(actions) do
    if vim.keycode(action.key) == key then
      return s, { action = action }
    end
  end
  if key == "/" then
    return search(s, s.query)
  end
  return s
end

---@param actions embark.Action[]
---@return string[]
local function format(actions)
  return vim.tbl_map(function(a)
    return (" %-3s %s "):format(a.key, a.label)
  end, actions)
end

---@param prompt string
---@param actions embark.Action[]
local function open(prompt, actions)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local width = vim.fn.strdisplaywidth(prompt) + 2
  for _, line in ipairs(format(actions)) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  width = math.max(1, math.min(math.max(width, 40), vim.o.columns - 4))
  local height = math.max(1, math.min(#actions, vim.o.lines - 6))
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2) - 1),
    width = width,
    height = height,
    style = "minimal",
    border = vim.o.winborder == "" and "rounded" or nil,
    title = " " .. prompt .. " ",
    title_pos = "center",
    footer = "",
    focusable = false,
    noautocmd = true,
    zindex = 250, -- above pickers and their previews
  })
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false
  return win, buf
end

local NAMESPACE = vim.api.nvim_create_namespace("embark.float")

---@param win integer
---@param buf integer
---@param s embark.float.State
---@param actions embark.Action[]
local function draw(win, buf, s, actions)
  local visible = M.visible(actions, s.query)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, format(visible))
  for row, action in ipairs(visible) do
    vim.api.nvim_buf_set_extmark(buf, NAMESPACE, row - 1, 1, { end_col = 1 + #action.key, hl_group = "Special" })
  end
  vim.api.nvim_win_set_cursor(win, { math.max(1, math.min(s.index, #visible)), 0 })
  local footer = s.searching and (" /" .. s.query .. "▏ ")
    or s.query ~= "" and (" /" .. s.query .. " ")
    or " / search "
  vim.api.nvim_win_set_config(win, { footer = footer, footer_pos = "left" })
  vim.cmd.redraw()
end

--- Blocks until an action is chosen or the menu is cancelled.
---@param req embark.MenuRequest
---@param on_choice fun(action?: embark.Action)
function M.menu(req, on_choice)
  local win, buf = open(req.prompt, req.actions)
  ---@type embark.float.State
  local state = { searching = req.prompter == "search", query = "", index = 1 }
  local ok, result = pcall(function()
    local done ---@type embark.float.Result?
    repeat
      draw(win, buf, state, req.actions)
      local got_key, key = pcall(vim.fn.getcharstr)
      -- <C-c> interrupts getcharstr() with an error
      state, done = M.step(state, got_key and key or CTRL_C, req.actions)
    until done
    return done
  end)
  if vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end
  vim.cmd.redraw()
  if not ok then
    on_choice(nil)
    error(result, 0)
  end
  on_choice(result.action)
end

return M
