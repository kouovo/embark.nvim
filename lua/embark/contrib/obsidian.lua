-- Obsidian notes: [[wiki links]], backlinks, open in the Obsidian app.
local ui = require("embark.ui")
local util = require("embark.util")

--- Note name of a wiki link: [[dir/Note#Heading|Alias]] -> "dir/Note"
---@param link string
local function note_name(link)
  return vim.trim((link:gsub("^!?%[%[", ""):gsub("%]%]$", ""):gsub("[|#].*$", "")))
end

--- Resolve a wiki link to an existing file (next to the current file, then the vault).
---@return string? path
local function resolve(link, vault)
  local name = note_name(link)
  if name == "" then
    return nil
  end
  local names = name:match("%.%w+$") and { name } or { name .. ".md", name }
  for _, dir in ipairs({ vim.fn.expand("%:p:h"), vault }) do
    for _, n in ipairs(names) do
      local p = vim.fs.joinpath(dir, n)
      if vim.fn.filereadable(p) == 1 then
        return p
      end
    end
  end
  -- shortest-path style link: match by basename anywhere in the vault
  local base = vim.fs.basename(names[1])
  return vim.fs.find(function(n, dir)
    return n == base and not dir:find("/%.")
  end, { path = vault, type = "file", limit = 1 })[1]
end

local function follow(link, vault)
  local path = resolve(link, vault)
  if path then
    util.open_path(path)
  else
    ui.notify("Note not found: " .. note_name(link), vim.log.levels.WARN)
  end
end

--- Grep the vault for links pointing at the note named by `link`.
local function backlinks(link, vault)
  local base = vim.fs.basename(note_name(link)):gsub("%.md$", "")
  local esc = vim.fn.escape(base, "\\^$.*+?()[]{}|")
  ui.finder().grep({
    search = "\\[\\[([^\\]|#]*/)?" .. esc .. "(\\.md)?[\\]|#]",
    regex = true,
    dirs = { vault },
  })
end

--- obsidian:// URI of a vault file of any type (md, excalidraw, pdf, images...);
--- nil for anything outside the vault, directories and hidden files.
---@param path string absolute path
---@return string?
local function app_uri(path, vault)
  path = vim.fs.normalize(path)
  if path:sub(1, #vault + 1) ~= vault .. "/" or vim.fn.isdirectory(path) == 1 then
    return nil
  end
  local rel = path:sub(#vault + 2)
  if rel:match("^%.") or rel:find("/%.") then
    return nil
  end
  return ("obsidian://open?vault=%s&file=%s"):format(vim.uri_encode(vim.fs.basename(vault)), vim.uri_encode(rel))
end

---@param opts { vault: string } vault directory
---@return embark.Extension
return function(opts)
  local vault = vim.fs.normalize(opts.vault)

  ---@param path string?
  local function add_open_in_app(add, key, label, path)
    local uri = path and app_uri(path, vault)
    if uri then
      add(key, label, function()
        vim.ui.open(uri)
      end)
    end
  end

  return {
    targets = {
      {
        name = "wikilink",
        order = 110,
        detect = function()
          local link = vim.bo.filetype == "markdown" and util.match_at_cursor("%[%[[^%]]+%]%]")
          return link and { label = link, link = link } or nil
        end,
        open = function(found)
          follow(found.link, vault)
        end,
      },
    },
    point = {
      {
        name = "obsidian_wikilink",
        order = 110,
        match = function(ctx)
          return ctx.targets.wikilink
        end,
        acts = function(add, ctx)
          local link = ctx.targets.wikilink.link
          add("O", "Follow note link", function()
            follow(link, vault)
          end)
          add("U", "Backlinks of linked note", function()
            backlinks(link, vault)
          end)
          add_open_in_app(add, "o", "Open linked note in Obsidian app", resolve(link, vault))
        end,
      },
      {
        name = "obsidian_note",
        order = 800,
        match = function(ctx)
          return ctx.is_file
        end,
        acts = function(add, ctx)
          add_open_in_app(add, "N", "Open this note in Obsidian app", vim.api.nvim_buf_get_name(ctx.buf))
        end,
      },
    },
    picker = {
      {
        name = "obsidian",
        order = 210, -- early so it's visible in a 10-row menu
        acts = function(add, ctx)
          add_open_in_app(add, "N", "Open in Obsidian app", ctx.item.path)
        end,
      },
    },
    files = {
      {
        name = "obsidian",
        order = 310,
        match = function(ctx)
          return not ctx.multi
        end,
        acts = function(add, ctx)
          add_open_in_app(add, "N", "Open in Obsidian app", ctx.entry.path)
        end,
      },
    },
  }
end
