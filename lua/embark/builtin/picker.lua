-- Built-in actions for picker items of any source. Actions for one particular
-- source ship with the picker's adapter, at order 100.
local become = require("embark.become")
local collect = require("embark.collect")
local ui = require("embark.ui")
local util = require("embark.util")

local function paths_of(items)
  local paths = {}
  for _, it in ipairs(items) do
    paths[#paths + 1] = it.path
  end
  return paths
end

--- Delete files from disk and drop their buffers; reports failures.
---@return integer deleted
local function delete_files(paths)
  local deleted = 0
  for _, p in ipairs(paths) do
    local ok, err = os.remove(p)
    if ok then
      deleted = deleted + 1
      util.forget_file(p)
    else
      ui.notify("Delete failed: " .. tostring(err), vim.log.levels.ERROR)
    end
  end
  return deleted
end

---@type embark.Provider[]
return {
  {
    name = "open",
    order = 200,
    acts = function(add, ctx)
      add("o", "Open", ctx.run("open"))
    end,
  },
  {
    name = "windows",
    order = 220,
    acts = function(add, ctx)
      local item = ctx.item
      if item.path then
        add("s", "Open in split", ctx.run("split"))
        add("v", "Open in vsplit", ctx.run("vsplit"))
        add("t", "Open in tab", ctx.run("tab"))
      end
      if item.path or item.buf then
        add(
          "O",
          "Open in other window",
          ctx.after_close(function()
            util.other_window()
            util.goto_item(item)
          end)
        )
      end
    end,
  },
  {
    name = "export",
    order = 230,
    acts = function(add, ctx)
      local picker, sel, multi = ctx.picker, ctx.sel, ctx.multi
      add("q", "Export selected to quickfix (embark-export)", ctx.run("qflist"))
      add("Q", "Export all to quickfix", ctx.run("qflist_all"))
      add("b", "Become another picker (embark-become)", function()
        become(picker)
      end)
      local collect_label = multi and ("Collect %d selected (embark-collect)"):format(#sel)
        or "Collect all results (embark-collect)"
      add("C", collect_label, function()
        local raw_sel = vim.tbl_map(function(it)
          return it.raw
        end, sel)
        collect.collect(picker, multi and raw_sel or picker.items())
      end)
      if picker.collection then
        add("X", multi and "Remove selected from collection" or "Remove from collection", function()
          collect.remove(picker, sel)
        end)
      end
    end,
  },
  {
    name = "copy",
    order = 250,
    acts = function(add, ctx)
      add("w", "Copy text", function()
        ui.copy(table.concat(
          vim.tbl_map(function(it)
            return it.text
          end, ctx.sel),
          "\n"
        ))
      end)
      local paths = paths_of(ctx.sel)
      if #paths == 0 then
        return
      end
      add("y", ctx.multi and "Copy paths" or "Copy path", function()
        ui.copy(table.concat(paths, "\n"))
      end)
      -- resolve now: closing the picker may change the current directory
      local rels = table.concat(vim.tbl_map(util.relative, paths), " ")
      add(
        "i",
        ctx.multi and "Insert relative paths" or "Insert relative path",
        ctx.after_close(function()
          util.insert(rels)
        end)
      )
    end,
  },
  {
    name = "directory",
    order = 260,
    match = function(ctx)
      return ctx.item.path
    end,
    acts = function(add, ctx)
      local path = ctx.item.path
      local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
      add(
        "d",
        "Open directory in explorer (dired)",
        ctx.after_close(function()
          util.open_path(dir, true)
        end)
      )
      add(
        "g",
        "Grep in directory",
        ctx.after_close(function()
          ui.finder().grep({ cwd = dir })
        end)
      )
      add(
        "f",
        "Find files in directory",
        ctx.after_close(function()
          ui.finder().files({ cwd = dir })
        end)
      )
      add("x", "Open with system app", function()
        vim.ui.open(path)
      end)
    end,
  },
  {
    name = "delete",
    order = 270,
    match = function(ctx)
      return ctx.picker.lists_files
    end,
    acts = function(add, ctx)
      local files = vim.tbl_filter(function(p)
        return vim.fn.isdirectory(p) == 0
      end, paths_of(ctx.sel))
      if #files == 0 then
        return
      end
      add("D", #files > 1 and ("Delete %d files"):format(#files) or "Delete file", function()
        local what = #files > 1 and (#files .. " files") or util.relative(files[1])
        if not ui.confirm("Delete " .. what .. "?") then
          return
        end
        local deleted = delete_files(files)
        if deleted > 0 then
          ui.notify("Deleted " .. (deleted > 1 and (deleted .. " files") or what))
        end
        ctx.picker.refresh()
      end)
    end,
  },
}
