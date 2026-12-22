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

--- `choose(index)` / `cancel()` act on the open menu like a user would.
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
      act()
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

  -- Needs a real input loop: feedkeys() always ends in normal mode.
  test("snacks: action keys work when the menu opens from insert mode", function()
    local dir = h.tmpdir({ ["a.txt"] = "", ["b.txt"] = "" })
    local nvim = vim.fn.jobstart({ vim.v.progpath, "--clean", "--embed", "--headless" }, { rpc = true })
    local function lua(code, ...)
      return vim.rpcrequest(nvim, "nvim_exec_lua", code, { ... })
    end
    local function wait_for(what, code)
      h.wait(what, function()
        return lua(code) == true -- a nil arrives as vim.NIL, which is truthy
      end)
    end
    lua(
      [[
      local rtp, dir = ...
      vim.o.rtp = rtp
      vim.o.columns, vim.o.lines = 120, 40
      require("snacks").setup({ picker = {
        ui_select = true,
        actions = { embark = function(p, item) require("embark").act(p, item) end },
        win = { input = { keys = { ["<c-e>"] = { "embark", mode = { "n", "i" } } } } },
      } })
      require("embark").setup({ adapter = "snacks", picker = { { name = "t", acts = function(add)
        add("y", "Test", function() vim.g.ran = true end)
      end } } })
      Snacks.picker.files({ cwd = dir })
    ]],
      vim.o.rtp,
      dir
    )
    wait_for(
      "files",
      [[
      local p = Snacks.picker.get({ source = "files" })[1]
      return p and #p:items() == 2 and vim.fn.mode() == "i"]]
    )
    vim.rpcrequest(nvim, "nvim_input", "<C-e>")
    wait_for(
      "menu",
      [[
      local m = Snacks.picker.get({ source = "select" })[1]
      return m and #m:items() > 0 and vim.api.nvim_get_current_win() == m.list.win.win]]
    )
    vim.rpcrequest(nvim, "nvim_input", "y")
    wait_for("action", "return vim.g.ran")
    wait_for("insert mode back in the picker", [[return vim.fn.mode() == "i"]])
    vim.fn.jobstop(nvim)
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
