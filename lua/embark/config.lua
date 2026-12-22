-- Options, parsed once by setup().
local registry = require("embark.registry")

local M = {
  adapter = nil, ---@type embark.Adapter every field except `picker` and `extension` is filled in
  explorer = nil, ---@type embark.Explorer?
  max_collections = 20,
}

local OPTIONS = { adapter = true, explorer = true, extensions = true, collect = true }

local function load(adapter)
  if type(adapter) == "string" then
    return require("embark.adapters." .. adapter)
  end
  return adapter
end

---@param opts? embark.Opts
function M.setup(opts)
  opts = opts or {}
  for key in pairs(opts) do
    if not OPTIONS[key] and not registry.is_kind(key) then
      error(("embark: unknown option %q"):format(key))
    end
  end
  vim.validate("adapter", opts.adapter, { "string", "table" }, true)
  vim.validate("explorer", opts.explorer, { "string", "table" }, true)
  vim.validate("collect", opts.collect, "table", true)

  -- whatever an adapter leaves out comes from the reference implementation
  M.adapter = vim.tbl_deep_extend("force", require("embark.adapters.vim_select"), load(opts.adapter) or {})
  M.explorer = load(opts.explorer)
  M.max_collections = opts.collect and opts.collect.max or 20

  registry.reset()
  registry.extend(require("embark.builtin"))
  registry.extend(M.adapter.extension or {})
  for _, ext in ipairs(opts.extensions or {}) do
    registry.extend(ext)
  end
  registry.extend(opts)
end

return M
