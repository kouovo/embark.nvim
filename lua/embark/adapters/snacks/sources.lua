-- Actions for particular snacks picker sources. `ctx.item.raw` is the snacks item.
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

---@param sources string[]
local function from(sources)
  return function(ctx)
    return vim.tbl_contains(sources, ctx.source)
  end
end

---@param source_pattern string Lua pattern
---@param field string raw item field the actions need
local function with_field(source_pattern, field)
  return function(ctx)
    return ctx.source and ctx.source:match(source_pattern) and ctx.item.raw[field]
  end
end

---@type embark.Provider[]
return {
  {
    name = "snacks_buffers",
    order = 100,
    match = with_field("^buffers$", "buf"),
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
    name = "snacks_git_log",
    order = 100,
    match = with_field("^git_log", "commit"),
    acts = function(add, ctx)
      local commit, cwd = ctx.item.raw.commit, ctx.picker.cwd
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
      add("G", "Open commit on GitHub", function()
        Snacks.gitbrowse({ what = "commit", commit = commit, cwd = cwd })
      end)
    end,
  },
  {
    name = "snacks_git_branches",
    order = 100,
    match = with_field("^git_branches$", "branch"),
    acts = function(add, ctx)
      local branch, cwd = ctx.item.raw.branch, ctx.picker.cwd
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
    name = "snacks_git_status",
    order = 100,
    match = from({ "git_status" }),
    acts = function(add, ctx)
      add("S", "Stage / unstage", ctx.run("git_stage"))
      add("U", "Restore (discard changes)", ctx.run("git_restore"))
    end,
  },
  {
    name = "snacks_diagnostics",
    order = 100,
    match = with_field("^diagnostics", "item"),
    acts = function(add, ctx)
      local item = ctx.item
      add("E", "Copy diagnostic message", function()
        ui.copy(item.raw.item.message)
      end)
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
    name = "snacks_lsp_symbols",
    order = 100,
    match = with_field("^lsp_.*symbols", "name"),
    acts = function(add, ctx)
      local item = ctx.item
      add(
        "R",
        "Find references",
        ctx.after_close(function()
          util.goto_item(item)
          Snacks.picker.lsp_references()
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
      add(
        "I",
        "Insert symbol name",
        ctx.after_close(function()
          util.insert(item.raw.name)
        end)
      )
    end,
  },
  {
    name = "snacks_help",
    order = 100,
    match = with_field("^help$", "tag"),
    acts = function(add, ctx)
      local command = ":help " .. ctx.item.raw.tag
      add("Y", "Copy " .. command, function()
        ui.copy(command)
      end)
    end,
  },
  {
    name = "snacks_keymaps",
    order = 100,
    match = with_field("^keymaps$", "item"),
    acts = function(add, ctx)
      add("Y", "Copy lhs", function()
        ui.copy(ctx.item.raw.item.lhs)
      end)
    end,
  },
  {
    name = "snacks_grep",
    order = 100,
    match = from({ "grep", "grep_word", "grep_buffers", "lines" }),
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
