local embark = require("embark")
local h = require("helpers")

local function setup(files)
  local vault = h.tmpdir(files)
  local fake = h.fake_adapter()
  embark.setup({ adapter = fake, extensions = { require("embark.contrib.obsidian")({ vault = vault }) } })
  return vault, fake
end

test("obsidian: dwim follows links by vault path, then by basename", function()
  local vault = setup({ ["Note.md"] = "[[Deep|x]] [[dir/Top#H]]", ["a/b/Deep.md"] = "", ["dir/Top.md"] = "" })
  for col, target in pairs({ [2] = "a/b/Deep.md", [14] = "dir/Top.md" }) do
    vim.cmd.edit(vault .. "/Note.md")
    vim.bo.filetype = "markdown"
    vim.api.nvim_win_set_cursor(0, { 1, col })
    embark.dwim()
    h.eq(vault .. "/" .. target, vim.api.nvim_buf_get_name(0))
  end
end)

test("obsidian: app URI only for visible vault files", function()
  local vault, fake = setup({ ["My note.md"] = "word", [".obsidian/x"] = "word" })
  local opened
  local real_open = vim.ui.open
  vim.ui.open = function(uri)
    opened = uri
  end
  vim.cmd.edit(vim.fn.fnameescape(vault .. "/My note.md"))
  fake.pick = "N"
  embark.act_at_point()
  vim.ui.open = real_open
  h.eq("obsidian://open?vault=" .. vim.fs.basename(vault) .. "&file=My%20note.md", opened)

  vim.cmd.edit(vault .. "/.obsidian/x")
  embark.act_at_point()
  h.eq(false, vim.tbl_contains(h.keys(fake.menus[2]), "N"))
end)
