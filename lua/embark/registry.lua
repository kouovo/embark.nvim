-- Ordered, named entries behind every extension point.
local M = {}

local DEFAULT_ORDER = 50 -- before the built-ins (100+), so user actions win key conflicts

-- kind -> field every entry of that kind must have, with its type
local KINDS = {
  targets = { "detect", "function" },
  selection = { "acts", "function" },
  point = { "acts", "function" },
  picker = { "acts", "function" },
  files = { "acts", "function" },
  become = { "source", "string" },
}

---@type table<string, { id: string, order: integer, seq: integer, entry: table }[]>
local slots = {}
local seq = 0

function M.is_kind(kind)
  return KINDS[kind] ~= nil
end

function M.reset()
  slots = {}
end

--- Add an entry; one with the same name (become: key) is replaced.
---@param kind string
---@param entry table
function M.register(kind, entry)
  local field, field_type = unpack(KINDS[kind])
  local id_field = kind == "become" and "key" or "name"
  vim.validate("embark " .. kind .. " " .. id_field, entry[id_field], "string")
  vim.validate("embark " .. kind .. " " .. field, entry[field], field_type)
  vim.validate("embark " .. kind .. " order", entry.order, "number", true)
  local id, order = entry[id_field], entry.order or DEFAULT_ORDER
  local list = slots[kind] or {}
  slots[kind] = list
  for _, slot in ipairs(list) do
    if slot.id == id then
      slot.order, slot.entry = order, entry
      return
    end
  end
  seq = seq + 1
  list[#list + 1] = { id = id, order = order, seq = seq, entry = entry }
end

--- Register everything in an extension.
---@param ext embark.Extension
function M.extend(ext)
  for kind in pairs(KINDS) do
    for _, entry in ipairs(ext[kind] or {}) do
      M.register(kind, entry)
    end
  end
end

--- Entries of a kind in ascending order; ties keep registration order.
---@param kind string
---@return table[]
function M.list(kind)
  local sorted = vim.list_slice(slots[kind] or {})
  table.sort(sorted, function(a, b)
    if a.order ~= b.order then
      return a.order < b.order
    end
    return a.seq < b.seq
  end)
  return vim.tbl_map(function(slot)
    return slot.entry
  end, sorted)
end

--- Collect the actions of every matching provider; the first one to claim a key wins.
---@param kind string
---@param ctx table
---@return embark.Action[]
function M.actions(kind, ctx)
  local acts, used = {}, {}
  local function add(key, label, fn)
    if not used[key] then
      used[key] = true
      acts[#acts + 1] = { key = key, label = label, fn = fn }
    end
  end
  for _, provider in ipairs(M.list(kind)) do
    if not provider.match or provider.match(ctx) then
      provider.acts(add, ctx)
    end
  end
  return acts
end

return M
