-- Actions for what particular picker sources list: buffers, commits, symbols...
-- Shared by the picker adapters, which say what an item is with `item.kind` and
-- `item.name`, and understand the action names passed to `ctx.run`.
local ui = require("embark.ui")
local util = require("embark.util")

-- Emacs/Vim :DiffOrig: diff a buffer against its file on disk
local function diff_orig(buf)
  vim.api.nvim_set_current_buf(buf)
  local ft = vim.bo[buf].filetype
  vim.cmd("vertical new | setlocal buftype=nofile bufhidden=wipe noswapfile | read ++edit # | 0delete_ | diffthis")
  vim.bo.filetype = ft
  vim.cmd("wincmd p | diffthis")
end

-- codediff.nvim is optional; its actions only show up when it is installed
local function has_codediff()
  return vim.fn.exists(":CodeDiff") == 2
end

---@param kind embark.ItemKind
local function of_kind(kind)
  return function(ctx)
    return ctx.item.kind == kind
  end
end

---@type embark.Provider[]
return {
  {
    name = "buffer",
    order = 100,
    match = of_kind("buffer"),
    acts = function(add, ctx)
      local buf = ctx.item.buf
      add("K", ctx.multi and "Kill buffers" or "Kill buffer", ctx.run("bufdelete"))
      add("W", "Save buffer", function()
        vim.api.nvim_buf_call(buf, function()
          vim.cmd("write")
        end)
        ui.notify("Saved " .. vim.fn.bufname(buf))
      end)
      add(
        "=",
        "Diff buffer against file on disk",
        ctx.after_close(function()
          diff_orig(buf)
        end)
      )
    end,
  },
  {
    name = "commit",
    order = 100,
    match = of_kind("commit"),
    acts = function(add, ctx)
      local commit, cwd = ctx.item.name, ctx.picker.cwd
      add("Y", "Copy commit hash", function()
        ui.copy(commit)
      end)
      if has_codediff() then
        add(
          "=",
          "Show commit diff (CodeDiff)",
          ctx.after_close(function()
            vim.cmd("CodeDiff " .. commit .. "^ " .. commit)
          end)
        )
      end
      add("c", "Checkout commit", ctx.run("git_checkout"))
      add("R", "Revert commit", function()
        if ui.confirm("Revert " .. commit .. "?") then
          util.git({ "revert", "--no-edit", commit }, cwd, "Reverted " .. commit)
        end
      end)
    end,
  },
  {
    name = "branch",
    order = 100,
    match = of_kind("branch"),
    acts = function(add, ctx)
      local branch, cwd = ctx.item.name, ctx.picker.cwd
      add("c", "Checkout branch", ctx.run("git_checkout"))
      add("K", "Delete branch", ctx.run("git_branch_del"))
      add("m", "Merge into current branch", function()
        if ui.confirm("Merge " .. branch .. " into the current branch?") then
          util.git({ "merge", branch }, cwd, "Merged " .. branch)
        end
      end)
      if has_codediff() then
        add(
          "=",
          "Diff against working tree (CodeDiff)",
          ctx.after_close(function()
            vim.cmd("CodeDiff " .. branch)
          end)
        )
      end
      add("Y", "Copy branch name", function()
        ui.copy(branch)
      end)
    end,
  },
  {
    name = "git_change",
    order = 100,
    match = of_kind("git_change"),
    acts = function(add, ctx)
      add("S", "Stage / unstage", ctx.run("git_stage"))
      add("U", "Restore (discard changes)", ctx.run("git_restore"))
    end,
  },
  {
    name = "diagnostic",
    order = 100,
    match = of_kind("diagnostic"),
    acts = function(add, ctx)
      local item = ctx.item
      if item.name then
        add("E", "Copy diagnostic message", function()
          ui.copy(item.name)
        end)
      end
      add(
        "c",
        "Code action at diagnostic",
        ctx.after_close(function()
          util.goto_item(item)
          vim.lsp.buf.code_action()
        end)
      )
    end,
  },
  {
    name = "symbol",
    order = 100,
    match = of_kind("symbol"),
    acts = function(add, ctx)
      local item = ctx.item
      add(
        "R",
        "Find references",
        ctx.after_close(function()
          util.goto_item(item)
          ui.finder().lsp("references")
        end)
      )
      add(
        "n",
        "Rename symbol",
        ctx.after_close(function()
          util.goto_item(item)
          vim.lsp.buf.rename()
        end)
      )
      if item.name then
        add(
          "I",
          "Insert symbol name",
          ctx.after_close(function()
            util.insert(item.name)
          end)
        )
      end
    end,
  },
  {
    name = "help",
    order = 100,
    match = of_kind("help"),
    acts = function(add, ctx)
      local command = ":help " .. ctx.item.name
      add("Y", "Copy " .. command, function()
        ui.copy(command)
      end)
    end,
  },
  {
    name = "keymap",
    order = 100,
    match = of_kind("keymap"),
    acts = function(add, ctx)
      add("Y", "Copy lhs", function()
        ui.copy(ctx.item.name)
      end)
    end,
  },
  {
    name = "match",
    order = 100,
    match = of_kind("match"),
    acts = function(add, ctx)
      add("e", "Export all to quickfix & edit (wgrep)", ctx.run("qflist_all"))
      add("r", "Replace in all results (:cdo)", function()
        ctx.picker.run("qflist_all")
        vim.schedule(function()
          local tail = "/ge | update"
          local cmd = ":cdo s/\\V" .. vim.fn.escape(ctx.picker.query, [[\/]]) .. "/" .. tail
          vim.api.nvim_feedkeys(cmd .. vim.keycode(("<Left>"):rep(#tail)), "n", false)
        end)
      end)
    end,
  },
}
