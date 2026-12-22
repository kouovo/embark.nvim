-- embark-act inside a file explorer: actions for the entry under the cursor,
-- or for every entry of a visual selection (embark-act-all).
local config = require("embark.config")
local registry = require("embark.registry")
local ui = require("embark.ui")

---@param refresh? fun() re-read the file system into the explorer
return function(refresh)
  if not config.explorer then
    return ui.notify("No embark explorer configured", vim.log.levels.WARN)
  end
  local session = config.explorer.session()
  session.refresh = refresh or session.refresh
  local sel = session.entries
  local entry, multi = sel[1], #sel > 1
  if not entry then
    return ui.notify("Nothing to act on")
  end
  ---@type embark.FilesCtx
  local ctx = {
    session = session,
    sel = sel,
    files = vim.tbl_filter(function(e)
      return not e.is_dir
    end, sel),
    entry = entry,
    multi = multi,
    dir = entry.is_dir and entry.path or vim.fs.dirname(entry.path),
    after_close = function(fn)
      return function()
        session.leave()
        fn()
      end
    end,
  }
  local label = multi and (#sel .. " entries") or (entry.name .. (entry.is_dir and "/" or ""))
  ui.menu("Act on " .. label, registry.actions("files", ctx), { hooks = session.hooks, select = session.select })
end
