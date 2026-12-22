-- What is under the cursor, according to the registered targets.
local registry = require("embark.registry")
local util = require("embark.util")

local M = {}

--- Text of the active visual selection.
---@return embark.SelectionCtx
function M.selection()
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })
  return { text = table.concat(lines, "\n"), first_line = lines[1] or "" }
end

--- Run every detector. `label` comes from the last target found.
---@return table<string, embark.Found> found, string? label
function M.detect()
  local found, label = {}, nil
  for _, target in ipairs(registry.list("targets")) do
    local hit = target.detect(found)
    if hit then
      found[target.name] = hit
      label = hit.label
    end
  end
  return found, label
end

--- Run the default action of the first target that has one.
---@return boolean opened
function M.open()
  local found = M.detect()
  for _, target in ipairs(registry.list("targets")) do
    if found[target.name] and target.open then
      target.open(found[target.name])
      return true
    end
  end
  return false
end

function M.url()
  local url = util.match_at_cursor("https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+")
  return url and (url:gsub("[%.,;:%)%]]+$", ""))
end

--- Existing file/dir under the cursor (relative to cwd or the current file).
--- Requires a `/`, `.` or `~` so plain identifiers aren't mistaken for paths.
---@return { label: string, path: string, is_dir: boolean }?
function M.path()
  local cfile = vim.fn.expand("<cfile>")
  if cfile == "" or not cfile:find("[/.~]") then
    return nil
  end
  for _, p in ipairs({ cfile, vim.fs.joinpath(vim.fn.expand("%:p:h"), cfile) }) do
    p = vim.fn.fnamemodify(vim.fn.expand(p), ":p")
    if vim.uv.fs_stat(p) then
      return { label = cfile, path = p, is_dir = vim.fn.isdirectory(p) == 1 }
    end
  end
end

function M.hex_color()
  return util.match_at_cursor("#%x%x%x%x%x%x%f[^%x]") or util.match_at_cursor("#%x%x%x%f[^%x]")
end

return M
