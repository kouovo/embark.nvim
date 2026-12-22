-- Built-in actions for file explorer entries.
local config = require("embark.config")
local ui = require("embark.ui")
local util = require("embark.util")

local EXEC_BITS = 73 -- 0o111

local function paths_of(entries)
  return vim.tbl_map(function(e)
    return e.path
  end, entries)
end

local function toggle_executable(entries)
  for _, e in ipairs(entries) do
    local mode = assert(vim.uv.fs_stat(e.path)).mode
    local is_exec = bit.band(mode, EXEC_BITS) ~= 0
    assert(vim.uv.fs_chmod(e.path, is_exec and bit.band(mode, bit.bnot(EXEC_BITS)) or bit.bor(mode, EXEC_BITS)))
  end
end

---@return string? error
local function trash(paths)
  -- macOS 15+ ships /usr/bin/trash; Linux uses GLib's gio
  local cmd = vim.fn.executable("trash") == 1 and { "trash" } or { "gio", "trash", "--" }
  local r = vim.system(vim.list_extend(cmd, paths), { text = true }):wait()
  return r.code ~= 0 and vim.trim(r.stderr) or nil
end

local function rename(ctx)
  local entry = ctx.entry
  vim.ui.input({ prompt = "Rename to: ", default = entry.name, completion = "file" }, function(to)
    if not to or to == "" or to == entry.name then
      return
    end
    to = to:sub(1, 1) == "/" and to or vim.fs.joinpath(vim.fs.dirname(entry.path), to)
    vim.fn.mkdir(vim.fs.dirname(to), "p")
    config.adapter.rename_file(entry.path, to, function(ok)
      if ok then
        ui.notify("Renamed to " .. util.relative(to))
      end
      ctx.session.refresh()
    end)
  end)
end

---@type embark.Provider[]
return {
  {
    name = "open",
    order = 100,
    acts = function(add, ctx)
      local files, multi = ctx.files, ctx.multi
      if not multi then
        add("o", ctx.entry.is_dir and "Enter directory" or "Open", ctx.session.enter)
      end
      if #files == 0 then
        return
      end
      local function edit(cmd)
        return ctx.after_close(function()
          for _, e in ipairs(files) do
            vim.cmd[cmd](vim.fn.fnameescape(e.path))
          end
        end)
      end
      local n = multi and (" (%d files)"):format(#files) or ""
      add("o", "Open" .. n, edit("edit"))
      add("s", "Open in split" .. n, edit("split"))
      add("v", "Open in vsplit" .. n, edit("vsplit"))
      add("t", "Open in tab" .. n, edit("tabedit"))
      if not multi then
        add(
          "O",
          "Open in other window",
          ctx.after_close(function()
            util.other_window()
            vim.cmd.edit(vim.fn.fnameescape(ctx.entry.path))
          end)
        )
      end
      add(
        "q",
        "Export to quickfix",
        ctx.after_close(function()
          vim.fn.setqflist(vim.tbl_map(function(e)
            return { filename = e.path, lnum = 1, text = e.name }
          end, files))
          vim.cmd.copen()
        end)
      )
    end,
  },
  {
    name = "copy",
    order = 200,
    acts = function(add, ctx)
      local multi, paths = ctx.multi, paths_of(ctx.sel)
      local rels = vim.tbl_map(util.relative, paths)
      add("y", multi and "Copy absolute paths" or "Copy absolute path", function()
        ui.copy(table.concat(paths, "\n"))
      end)
      add("Y", multi and "Copy relative paths" or "Copy relative path", function()
        ui.copy(table.concat(rels, "\n"))
      end)
      add("n", multi and "Copy names" or "Copy name", function()
        ui.copy(table.concat(
          vim.tbl_map(function(e)
            return e.name
          end, ctx.sel),
          "\n"
        ))
      end)
      add(
        "i",
        multi and "Insert relative paths" or "Insert relative path",
        ctx.after_close(function()
          util.insert(table.concat(rels, " "))
        end)
      )
    end,
  },
  {
    name = "directory",
    order = 300,
    match = function(ctx)
      return not ctx.multi
    end,
    acts = function(add, ctx)
      local entry, dir = ctx.entry, ctx.dir
      local where = entry.is_dir and "directory" or "parent directory"
      add(
        "g",
        "Grep in " .. where,
        ctx.after_close(function()
          ui.finder().grep({ cwd = dir })
        end)
      )
      add(
        "f",
        "Find files in " .. where,
        ctx.after_close(function()
          ui.finder().files({ cwd = dir })
        end)
      )
      add("c", ":tcd to " .. vim.fn.fnamemodify(dir, ":~"), function()
        vim.cmd.tcd(vim.fn.fnameescape(dir))
        ui.notify("tcd " .. vim.fn.getcwd())
      end)
      add("r", "Rename / move", function()
        rename(ctx)
      end)
      add("x", "Open with system app", function()
        vim.ui.open(entry.path)
      end)
    end,
  },
  {
    name = "modify",
    order = 400,
    acts = function(add, ctx)
      local sel, files, multi = ctx.sel, ctx.files, ctx.multi
      if #files > 0 then
        add("X", "Toggle executable", function()
          toggle_executable(files)
          ui.notify("Toggled +x on " .. (multi and (#files .. " files") or ctx.entry.name))
        end)
      end
      add("D", multi and ("Trash %d entries"):format(#sel) or "Trash", function()
        local what = multi and (#sel .. " entries") or util.relative(ctx.entry.path)
        if not ui.confirm("Move " .. what .. " to trash?") then
          return
        end
        local paths = paths_of(sel)
        local err = trash(paths)
        if err then
          ui.notify("Trash failed: " .. err, vim.log.levels.ERROR)
        else
          vim.iter(paths):each(util.forget_file)
          ui.notify("Trashed " .. what)
        end
        ctx.session.refresh()
      end)
    end,
  },
}
