-- Contract every adapter has to meet, plus behavior specific to each one.
local embark = require("embark")
local h = require("helpers")
local eq = h.eq

local function use_plugin(name)
  local path = vim.fs.joinpath(vim.env.PLUGINS or "", name)
  if vim.fn.isdirectory(path) == 0 then
    io.stderr:write("skip: " .. name .. " not found\n")
    return false
  end
  vim.opt.rtp:append(path)
  return true
end

--- `choose(index)` / `cancel()` act on the open menu like a user would. A menu
--- that blocks (`driver.blocking`) gets them before it opens, as typeahead.
local function contract(name, driver)
  local function menu(act)
    local results, ran = {}, {}
    embark.setup({ adapter = name })
    local actions = {}
    for i, key in ipairs({ "a", "g" }) do
      actions[i] = {
        key = key,
        label = "Action " .. key,
        fn = function()
          ran[#ran + 1] = key
        end,
      }
    end
    driver.with(function()
      if driver.blocking then
        act()
      end
      require("embark.ui").menu("Prompt", actions, {
        hooks = {
          before = function(cancel)
            results[#results + 1] = cancel and "cancel" or "run"
          end,
          after = function()
            results[#results + 1] = "after"
          end,
        },
      })
      if not driver.blocking then
        act()
      end
      h.wait("menu result", function()
        return #results >= 2
      end)
      vim.wait(100) -- a second callback would arrive by now
    end)
    return results, ran
  end

  test(name .. " contract: choosing runs the action once", function()
    local results, ran = menu(function()
      driver.choose(2)
    end)
    eq({ "run", "after" }, results)
    eq({ "g" }, ran)
  end)

  test(name .. " contract: cancelling reports back", function()
    local results, ran = menu(driver.cancel)
    eq({ "cancel", "after" }, results)
    eq({}, ran)
  end)

  test(name .. " contract: every capability is available", function()
    embark.setup({ adapter = name })
    local adapter = require("embark.config").adapter
    for _, field in ipairs({ "menu", "select", "notify", "copy", "confirm", "delete_buffer", "rename_file" }) do
      eq("function", type(adapter[field]), field)
    end
    for _, field in ipairs({ "grep", "grep_word", "files", "lines", "lsp" }) do
      eq("function", type(adapter.finder[field]), "finder." .. field)
    end
  end)

  test(name .. " contract: rename", function()
    local dir = h.tmpdir({ ["a.txt"] = "x" })
    embark.setup({ adapter = name })
    vim.cmd.edit(dir .. "/a.txt")
    local ok
    require("embark.config").adapter.rename_file(dir .. "/a.txt", dir .. "/b.txt", function(r)
      ok = r
    end)
    h.wait("rename", function()
      return ok ~= nil
    end)
    eq(true, ok)
    eq(nil, vim.uv.fs_stat(dir .. "/a.txt"))
    eq({ "x" }, vim.fn.readfile(dir .. "/b.txt"))
    eq(dir .. "/b.txt", vim.api.nvim_buf_get_name(0))
  end)
end

---------------------------------------------------------------- vim_select
local pending
contract("vim_select", {
  with = function(fn)
    local real = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
      eq("a   Action a", opts.format_item(items[1]))
      pending = { items = items, on_choice = on_choice }
    end
    local ok, err = pcall(fn)
    vim.ui.select = real
    assert(ok, err)
  end,
  choose = function(i)
    pending.on_choice(pending.items[i], i)
  end,
  cancel = function()
    pending.on_choice(nil)
  end,
})

test("vim_select: rename refuses to overwrite", function()
  local dir = h.tmpdir({ a = "1", b = "2" })
  embark.setup()
  local adapter, ok = require("embark.config").adapter, nil
  adapter.notify = function() end
  local reference = require("embark.adapters.vim_select")
  local notify = reference.notify
  reference.notify = function() end
  adapter.rename_file(dir .. "/a", dir .. "/b", function(r)
    ok = r
  end)
  reference.notify = notify
  eq(false, ok)
  eq({ "2" }, vim.fn.readfile(dir .. "/b"))
end)

if vim.fn.executable("rg") == 1 then
  test("vim_select: grep fills quickfix, lines fills the location list", function()
    local dir = h.tmpdir({ ["a.txt"] = "x\nfoo.bar\nfooxbar" })
    embark.setup()
    local finder = require("embark.ui").finder()
    vim.fn.setqflist({})
    finder.grep({ search = "foo.bar", regex = false, cwd = dir })
    h.wait("quickfix", function()
      return #vim.fn.getqflist() > 0
    end)
    local qf = vim.fn.getqflist()
    eq(1, #qf)
    eq({ 2, dir .. "/a.txt" }, { qf[1].lnum, vim.api.nvim_buf_get_name(qf[1].bufnr) })
    vim.cmd("cclose")
    vim.cmd.edit(dir .. "/a.txt")
    finder.lines("foo")
    eq(2, #vim.fn.getloclist(0))
  end)
end

---------------------------------------------------------------- snacks
if use_plugin("snacks.nvim") then
  require("snacks").setup({ picker = { ui_select = true } })

  local function open_menu()
    h.wait("snacks menu", function()
      local menu = Snacks.picker.get({ source = "select" })[1]
      return menu
        and not menu:is_active()
        and #menu:items() > 0
        and vim.tbl_contains({ menu.input.win.win, menu.list.win.win }, vim.api.nvim_get_current_win())
    end)
    return Snacks.picker.get({ source = "select" })[1]
  end

  -- press an action key in the freshly opened menu
  local function press(key)
    open_menu()
    vim.api.nvim_feedkeys(key, "mx", false)
  end

  for prompter, window in pairs({ keys = "list", search = "input" }) do
    test("snacks: prompter " .. prompter .. " starts in the " .. window, function()
      embark.setup({ adapter = "snacks", prompter = prompter })
      require("embark.ui").menu("Prompt", { { key = "a", label = "A", fn = function() end } }, {
        hooks = { before = function() end, after = function() end },
      })
      local menu = open_menu()
      eq(menu[window].win.win, vim.api.nvim_get_current_win())
      menu:close()
    end)
  end

  contract("snacks", {
    with = function(fn)
      fn()
    end,
    choose = function(i)
      press(({ "a", "g" })[i])
    end,
    cancel = function()
      open_menu():close()
    end,
  })

  local function files_picker(dir)
    local picker = Snacks.picker.files({ cwd = dir })
    h.wait("files", function()
      return not picker:is_active() and #picker:items() == 2
    end)
    return picker
  end

  test("snacks: picker survives its menu, auto_close is restored", function()
    embark.setup({ adapter = "snacks" })
    local picker = files_picker(h.tmpdir({ ["a.txt"] = "", ["b.txt"] = "" }))
    local auto_close = picker.opts.auto_close
    embark.act(picker, picker:current())
    eq(false, picker.opts.auto_close)
    open_menu():close()
    h.wait("release", function()
      return picker.opts.auto_close == auto_close
    end)
    eq(nil, picker.closed)
    picker:close()
  end)

  test("snacks: action keys work when the menu opens from insert mode", function()
    local child = h.child(
      [[
      require("snacks").setup({ picker = {
        ui_select = true,
        actions = { embark = function(p, item) require("embark").act(p, item) end },
        win = { input = { keys = { ["<c-e>"] = { "embark", mode = { "n", "i" } } } } },
      } })
      require("embark").setup({ adapter = "snacks", picker = { { name = "t", acts = function(add)
        add("y", "Test", function() vim.g.ran = true end)
      end } } })
      Snacks.picker.files({ cwd = ... })
    ]],
      h.tmpdir({ ["a.txt"] = "", ["b.txt"] = "" })
    )
    child.wait(
      "files",
      [[
      local p = Snacks.picker.get({ source = "files" })[1]
      return p and #p:items() == 2 and vim.fn.mode() == "i"]]
    )
    child.input("<C-e>")
    child.wait(
      "menu",
      [[
      local m = Snacks.picker.get({ source = "select" })[1]
      return m and #m:items() > 0 and vim.api.nvim_get_current_win() == m.list.win.win]]
    )
    child.input("y")
    child.wait("action", "return vim.g.ran")
    child.wait("insert mode back in the picker", [[return vim.fn.mode() == "i"]])
    child.stop()
  end)

  test("snacks: become, then collect and remove", function()
    embark.setup({ adapter = "snacks" })
    local picker = files_picker(h.tmpdir({ ["a.txt"] = "", ["b.txt"] = "" }))
    embark.act(picker, picker:current())
    press("C")
    local collection
    h.wait("collection", function()
      collection = Snacks.picker.get({ source = "files" })[1]
      return collection and collection.opts.embark_collection and #collection:items() == 2
    end)
    embark.act(collection, collection:current())
    press("X")
    h.wait("removal", function()
      return #collection:items() == 1
    end)
    collection:close()
  end)
end

---------------------------------------------------------------- float
local float = require("embark.adapters.float")

local function typed(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "t", false)
end

local float_driver = {
  blocking = true,
  with = function(fn)
    fn()
  end,
  choose = function(i)
    typed(({ "a", "g" })[i])
  end,
  cancel = function()
    typed("<Esc>")
  end,
}

contract("float", float_driver)

--- Label of the action that `keys` choose, or nil when they cancel.
local function float_choice(prompter, keys)
  local actions = {}
  for key, label in vim.spairs({ c = "Copy path", o = "Open", v = "Open in vsplit" }) do
    actions[#actions + 1] = { key = key, label = label, fn = function() end }
  end
  local state = { searching = prompter == "search", query = "", index = 1 }
  for _, key in ipairs(keys) do
    local result
    state, result = float.step(state, vim.keycode(key), actions)
    if result then
      return result.action and result.action.label
    end
  end
  error("the menu is still open")
end

test("float: keys, moving and searching", function()
  eq("Open", float_choice("keys", { "o" }))
  eq("Copy path", float_choice("keys", { "z", "<CR>" }), "unknown keys are ignored")
  eq("Open", float_choice("keys", { "<Down>", "<CR>" }))
  eq("Open in vsplit", float_choice("keys", { "<C-n>", "<C-n>", "<C-n>", "<CR>" }))
  eq("Open in vsplit", float_choice("keys", { "/", "v", "s", "p", "<CR>" }))
  eq("Copy path", float_choice("search", { "v", "<BS>", "c", "o", "p", "y", "<CR>" }))
  eq("Copy path", float_choice("search", { "x", "x", "<CR>", "<Esc>", "c" }), "no match, then by key")
  eq(nil, float_choice("search", { "<Esc>", "<Esc>" }))
  eq(nil, float_choice("search", { "<C-c>" }))
end)

test("float: closes its window and keeps focus", function()
  local win = vim.api.nvim_get_current_win()
  embark.setup({ adapter = "float" })
  typed("a")
  require("embark.ui").menu("Prompt", {
    {
      key = "a",
      label = "A",
      fn = function()
        eq(1, #vim.api.nvim_list_wins())
        eq(win, vim.api.nvim_get_current_win())
      end,
    },
  }, { hooks = { before = function() end, after = function() end } })
end)

---------------------------------------------------------------- telescope, fzf-lua
-- What acting in a picker has to do, in a Neovim with a real input loop.
-- `<C-e>` acts; `spec.ready` is Lua that tells whether the picker shows `...` results.
---@param spec { name: string, setup: string, files: string, buffers: string, collection: string, ready: string, sources: table<string, string> }
local function picker_contract(spec)
  ---@param dir string
  local function open(dir)
    local child = h.child(spec.setup .. [[
      vim.cmd.cd(...)
      local adapter = vim.tbl_extend("force", require("embark.adapters.]] .. spec.name .. [["), {
        copy = function(text) vim.g.copied = text end,
        confirm = function() return true end,
        notify = function(msg) vim.g.notified = msg end,
      })
      local wrap = adapter.picker.wrap
      adapter.picker = vim.tbl_extend("force", adapter.picker, { wrap = function(raw)
        local picker = wrap(raw)
        vim.g.source, vim.g.query, vim.g.selected = picker.source, picker.query, #picker.selected()
        return picker
      end })
      require("embark").setup({ adapter = adapter })
      vim.api.nvim_create_user_command("Files", function() ]] .. spec.files .. " end, {}) vim.cmd('Files')", dir)
    function child.ready(count)
      child.wait(count .. " results", spec.ready, count)
    end
    function child.act(keys)
      child.lua("vim.g.source = nil")
      child.input("<C-e>")
      child.wait(
        "menu",
        [[
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          local title = vim.api.nvim_win_get_config(win).title
          if title and title[1][1]:match("^ Act on") then return vim.g.source ~= nil end
        end]]
      )
      child.input(keys)
    end
    child.ready(2)
    return child
  end

  local function scenario(what, files, fn)
    test(spec.name .. ": " .. what, function()
      local dir = h.tmpdir(files)
      local child = open(dir)
      local ok, err = xpcall(fn, debug.traceback, child, dir)
      child.stop()
      assert(ok, err)
    end)
  end

  local TWO = { ["a.txt"] = "needle", ["b.txt"] = "x\nneedle" }

  scenario("the picker survives cancelling and copying", TWO, function(child, dir)
    child.input("b.tx")
    child.ready(1)
    child.act("<Esc>")
    child.act("y")
    child.wait("copy", "return vim.g.copied == ...", dir .. "/b.txt")
    eq({ spec.sources.files, "b.tx", 1 }, child.lua("return { vim.g.source, vim.g.query, vim.g.selected }"))
    child.input("t")
    child.act("<Esc>")
    child.wait("typing goes on", "return vim.g.query == 'b.txt'")
  end)

  scenario("open, split and other window", TWO, function(child, dir)
    child.input("b.tx")
    child.ready(1)
    child.act("v")
    child.wait("vsplit", "return #vim.api.nvim_list_wins() == 2 and vim.fn.expand('%:p') == ...", dir .. "/b.txt")
    child.wait("normal mode", "return vim.fn.mode() == 'n'")
    child.lua("vim.cmd('only | Files')")
    child.ready(2)
    child.input("a.tx")
    child.ready(1)
    child.act("o")
    child.wait("open", "return #vim.api.nvim_list_wins() == 1 and vim.fn.expand('%:p') == ...", dir .. "/a.txt")
    child.wait("normal mode", "return vim.fn.mode() == 'n'")
  end)

  scenario("marked files", TWO, function(child)
    child.input("<Tab><Tab>")
    child.act("q")
    child.wait("quickfix", "return #vim.fn.getqflist() == 2")
    eq(2, child.lua("return vim.g.selected"))
  end)

  scenario("splits every marked file", TWO, function(child)
    child.input("<Tab><Tab>")
    child.act("s")
    child.wait("splits", "return #vim.api.nvim_list_wins() == 3")
  end)

  scenario("become grep, export all", TWO, function(child)
    child.input("txt")
    child.ready(2)
    child.act("b")
    child.input("g")
    child.wait("grep", spec.ready, 0)
    child.input("<BS><BS><BS>needle")
    child.ready(2)
    child.act("e")
    child.wait("quickfix", "return #vim.fn.getqflist() == 2")
    eq({ spec.sources.grep, "needle" }, child.lua("return { vim.g.source, vim.g.query }"))
    local lnums = child.lua([[return vim.tbl_map(function(i) return i.lnum end, vim.fn.getqflist())]])
    table.sort(lnums) -- rg searches files in parallel
    eq({ 1, 2 }, lnums)
  end)

  scenario("collect, then remove", TWO, function(child, dir)
    child.act("C")
    child.wait("collection", spec.collection)
    child.ready(2)
    child.input("a.tx")
    child.ready(1)
    child.act("X")
    child.ready(0)
    child.input("<BS><BS><BS><BS>")
    child.ready(1)
    child.act("y")
    child.wait("the other file is left", "return vim.g.copied == ...", dir .. "/b.txt")
    eq(spec.sources.files, child.lua("return vim.g.source"))
  end)

  scenario("kill a buffer, stay in the picker", { ["one.txt"] = "", ["two.txt"] = "" }, function(child)
    child.input("<Esc><Esc>")
    child.wait("picker to close", "return #vim.api.nvim_list_wins() == 1 and vim.fn.mode() == 'n'")
    child.lua("vim.cmd.edit('one.txt') vim.cmd.edit('two.txt') vim.o.hidden = true " .. spec.buffers)
    child.wait("buffers", "return vim.fn.mode():match('[it]') ~= nil")
    child.input("one")
    child.ready(1)
    child.act("K")
    child.wait("buffer to go", "return vim.fn.bufloaded('one.txt') == 0")
    eq({ spec.sources.buffers, 1 }, child.lua("return { vim.g.source, vim.fn.bufloaded('two.txt') }"))
    child.ready(0) -- open again, without the buffer
  end)

  scenario("delete", TWO, function(child, dir)
    child.input("a.tx")
    child.ready(1)
    child.act("D")
    h.wait("deletion", function()
      return not vim.uv.fs_stat(dir .. "/a.txt")
    end)
    child.ready(0)
    child.input("<BS><BS><BS><BS>")
    child.ready(1)
  end)
end

if use_plugin("plenary.nvim") and use_plugin("telescope.nvim") then
  contract("telescope", float_driver)

  picker_contract({
    name = "telescope",
    setup = [[
      local embark = require("embark.adapters.telescope").action
      require("telescope").setup({ defaults = { mappings = { i = { ["<C-e>"] = embark } } } })
    ]],
    files = [[require("telescope.builtin").find_files()]],
    buffers = [[require("telescope.builtin").buffers()]],
    collection = [[
      local picker = require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
      return picker ~= nil and picker.embark ~= nil]],
    ready = [[
      local picker = require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
      local count = picker and picker.manager and picker.manager:num_results()
      return count == ... and vim.fn.mode() == "i" and (count == 0 or picker:get_selection() ~= nil)]],
    sources = { files = "find_files", buffers = "buffers", grep = "live_grep" },
  })
end

if vim.fn.executable("fzf") == 1 and use_plugin("fzf-lua") then
  contract("fzf-lua", float_driver)

  picker_contract({
    name = "fzf-lua",
    setup = [[
      require("fzf-lua").setup({
        winopts = { preview = { hidden = true } },
        defaults = { actions = { ["ctrl-e"] = require("embark.adapters.fzf-lua").action } },
      })
    ]],
    files = [[require("fzf-lua").files()]],
    buffers = [[require("fzf-lua").buffers()]],
    collection = [[
      local win = require("fzf-lua.utils").fzf_winobj()
      return win ~= nil and win._o.embark ~= nil]],
    -- fzf shows "matched/total" in its own window
    ready = [[
      if vim.fn.mode() ~= "t" then return false end
      local screen = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
      return tonumber(screen:match("(%d+)/%d+")) == ...]],
    sources = { files = "files", buffers = "buffers", grep = "live_grep" },
  })
end

---------------------------------------------------------------- mini.files
if use_plugin("mini.files") then
  test("mini-files: act on an entry from the target window", function()
    local dir = h.tmpdir({ ["a.txt"] = "x", ["b.txt"] = "y" })
    require("mini.files").setup({ windows = { preview = false } })
    local fake = h.fake_adapter()
    embark.setup({ adapter = fake, explorer = "mini-files" })
    local win = vim.api.nvim_get_current_win()
    MiniFiles.open(dir, false)
    embark.files()
    eq("Act on a.txt", fake.menus[1].prompt)
    eq("function", type(fake.menus[1].select))
    fake.pick = "s"
    embark.files()
    eq(nil, MiniFiles.get_explorer_state())
    eq(dir .. "/a.txt", vim.api.nvim_buf_get_name(0))
    eq(true, vim.api.nvim_win_is_valid(win))
  end)

  test("mini-files: visual selection and default refresh", function()
    local dir = h.tmpdir({ ["a.txt"] = "x", ["b.txt"] = "y" })
    local fake = h.fake_adapter()
    embark.setup({ adapter = fake, explorer = "mini-files" })
    MiniFiles.open(dir, false)
    vim.api.nvim_feedkeys("Vj", "nx!", false)
    embark.files()
    eq("Act on 2 entries", fake.menus[1].prompt)
    os.remove(dir .. "/a.txt")
    require("embark.adapters.mini-files").session().refresh()
    eq(1, vim.api.nvim_buf_line_count(0))
    MiniFiles.close()
  end)
end
