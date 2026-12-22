-- Emacs embark for Neovim: act on the thing at point, a picker item or a file
-- explorer entry. Headless: every window comes from an adapter. No keymaps.
local M = {}

local configured = false

--- Configure embark. Optional; calling it again starts over from the defaults,
--- dropping everything added with register_*.
---@param opts? embark.Opts
function M.setup(opts)
  require("embark.config").setup(opts)
  configured = true
end

local function ensure_setup()
  if not configured then
    M.setup()
  end
end

---@param kind string
---@param entry table
local function register(kind, entry)
  ensure_setup()
  require("embark.registry").register(kind, entry)
end

--- Teach embark to recognize something under the cursor.
---@param target embark.Target
function M.register_target(target)
  register("targets", target)
end

--- Add actions for a visual selection.
---@param provider embark.Provider
function M.register_selection(provider)
  register("selection", provider)
end

--- Add actions for the thing at point.
---@param provider embark.Provider
function M.register_point(provider)
  register("point", provider)
end

--- Add actions for picker items.
---@param provider embark.Provider
function M.register_picker(provider)
  register("picker", provider)
end

--- Add actions for file explorer entries.
---@param provider embark.Provider
function M.register_files(provider)
  register("files", provider)
end

--- Add a picker to switch to with "Become".
---@param become embark.Become
function M.register_become(become)
  register("become", become)
end

--- Act on a picker item, or on all marked items (embark-act / act-all).
---@param picker any the UI's own picker object
---@param item any? the UI's own item; nil does nothing
function M.act(picker, item)
  ensure_setup()
  require("embark.picker")(picker, item)
end

--- Act on the visual selection or the thing under the cursor.
function M.act_at_point()
  ensure_setup()
  require("embark.point")()
end

--- Act on the file explorer entry under the cursor or the selected entries.
---@param refresh? fun() re-read the file system into the explorer (default: the adapter's)
function M.files(refresh)
  ensure_setup()
  require("embark.files")(refresh)
end

--- Run the default action for the thing at point (embark-dwim).
function M.dwim()
  ensure_setup()
  require("embark.dwim")()
end

--- Reopen a collection made with "Collect" (embark-collect).
function M.collections()
  ensure_setup()
  require("embark.collect").list()
end

return M
