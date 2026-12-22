local embark = require("embark")
local h = require("helpers")
local eq = h.eq

local function setup(opts)
  local fake = h.fake_adapter()
  embark.setup(vim.tbl_extend("force", { adapter = fake }, opts or {}))
  return fake
end

local function has(menu, key)
  return vim.tbl_contains(h.keys(menu), key)
end

test("core never loads a UI plugin or adapter it wasn't asked for", function()
  local script = [[
    vim.o.verbose = 0 -- `-l` sets 1, which makes expand("<cword>") raise on a blank line
    require("embark").setup()
    require("embark").act_at_point()
    for name in pairs(package.loaded) do
      if name:find("^embark%.adapters") or name:find("^snacks") or name:find("^mini") then io.write(name, " ") end
    end
  ]]
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, "S").source:sub(2))))
  local r = vim
    .system({ vim.v.progpath, "--clean", "--headless", "--cmd", "set rtp^=" .. root, "-l", "-" }, { stdin = script })
    :wait(10000)
  eq({ 0, "embark.adapters.vim_select " }, { r.code, r.stdout }, r.stderr)
end)

test("setup rejects unknown options and malformed entries", function()
  eq(false, (pcall(embark.setup, { adaptor = "snacks" })))
  eq(false, (pcall(embark.setup, { prompter = "serach" })))
  eq(false, (pcall(embark.setup, { point = { { name = "x" } } })))
end)

for _, case in ipairs({
  { "word", "say hello", 5, "hello", { "g", "o", "r", "w" } },
  { "url", "see https://x.org/a).", 6, "https://x.org/a", { "x", "y" } },
  { "color", "c #ff8800", 4, "ff8800", { "#", "g", "o", "r", "w" } },
  { "number", "n 42", 2, "42", { "#", "g", "o", "r", "w" } },
}) do
  local name, line, col, label, keys = unpack(case)
  test("act at point: " .. name, function()
    local fake = setup()
    h.buffer({ line }, 1, col)
    embark.act_at_point()
    eq("Act on " .. label, fake.menus[1].prompt)
    eq(keys, h.keys(fake.menus[1]))
  end)
end

test("act at point: path", function()
  local dir = h.tmpdir({ ["a.txt"] = "x" })
  local fake = setup()
  h.buffer({ dir .. "/a.txt" }, 1, 3)
  fake.pick = "f"
  embark.act_at_point()
  eq({ "f", "v", "O", "y" }, h.keys(fake.menus[1]))
  eq(dir .. "/a.txt", vim.api.nvim_buf_get_name(0))
end)

test("act at point: diagnostic", function()
  local fake = setup()
  h.buffer({ "bad" }, 1, 0)
  vim.diagnostic.set(vim.api.nvim_create_namespace("t"), 0, { { lnum = 0, col = 0, message = "oops" } })
  fake.pick = "E"
  embark.act_at_point()
  eq({ "copy", "oops" }, h.find(fake.log, "copy"))
end)

test("number conversion replaces the word", function()
  local fake = setup()
  h.buffer({ "n 42" }, 1, 2)
  fake.pick = "#"
  embark.act_at_point()
  for _, a in ipairs(fake.menus[2].actions) do
    if a.key == "2" then
      a.fn()
    end
  end
  eq("n 0x2a", vim.api.nvim_get_current_line())
end)

test("act on a visual selection", function()
  local fake = setup()
  h.buffer({ "one two" }, 1, 0)
  vim.api.nvim_feedkeys("vee", "nx!", false)
  fake.pick = "w"
  embark.act_at_point()
  eq({ "g", "o", "r", "w" }, h.keys(fake.menus[1]))
  eq({ "copy", "one two" }, h.find(fake.log, "copy"))
end)

test("a failing action is reported", function()
  local fake = setup({
    point = {
      {
        name = "boom",
        acts = function(add)
          add("!", "Boom", function()
            error("kaboom")
          end)
        end,
      },
    },
  })
  h.buffer({ "x" }, 1, 0)
  fake.pick = "!"
  embark.act_at_point()
  assert(h.find(fake.log, "notify")[2]:find("kaboom"))
end)

test("user actions win key conflicts, and a name replaces a provider", function()
  local fake = setup()
  local function provider(name, order, key, label)
    return {
      name = name,
      order = order,
      acts = function(add)
        add(key, label, function() end)
      end,
    }
  end
  embark.register_point(provider("mine", nil, "g", "Mine"))
  embark.register_point(provider("copy", 750, "w", "My copy"))
  h.buffer({ "word" }, 1, 0)
  embark.act_at_point()
  local labels = {}
  for _, a in ipairs(fake.menus[1].actions) do
    labels[a.key] = a.label
  end
  eq("Mine", labels.g)
  eq("My copy", labels.w)
  eq({ "g", "o", "r", "w" }, h.keys(fake.menus[1]))
end)

test("custom target: point actions, label and dwim", function()
  local opened
  local fake = setup()
  embark.register_target({
    name = "ticket",
    detect = function()
      local id = require("embark.util").match_at_cursor("#T%d+")
      return id and { label = id, id = id }
    end,
    open = function(found)
      opened = found.id
    end,
  })
  h.buffer({ "fix #T12 now" }, 1, 5)
  embark.act_at_point()
  eq(false, has(fake.menus[1] or { actions = {} }, "g"), "word actions are off on a target")
  embark.dwim()
  eq("#T12", opened)
end)

test("dwim falls back to grep word", function()
  local fake = setup()
  h.buffer({ "word" }, 1, 0)
  embark.dwim()
  eq({ "grep_word", "word" }, fake.log[1])
end)

test("picker: menu, hold and source-specific provider", function()
  local fake = setup()
  embark.register_picker({
    name = "special",
    match = function(ctx)
      return ctx.source == "files"
    end,
    acts = function(add, ctx)
      add("!", "Special", ctx.run("special"))
    end,
  })
  local items = { { text = "a", path = "/tmp/a" } }
  local p = h.fake_picker(items)
  fake.pick = "!"
  embark.act(p, items[1])
  eq("Act on a", fake.menus[1].prompt)
  eq("!", h.keys(fake.menus[1])[1])
  eq({ "run:special" }, p.calls)
  eq(false, p.held, "hold released")
  embark.act(p, nil)
  eq(1, #fake.menus, "no item, no menu")
end)

test("picker: deleting a file keeps buffers with a longer name", function()
  local dir = h.tmpdir({ foo = "x", foobar = "y" })
  vim.cmd.edit(dir .. "/foobar")
  local buf = vim.api.nvim_get_current_buf()
  local fake = setup()
  local items = { { text = "foo", path = dir .. "/foo" } }
  local p = h.fake_picker(items)
  fake.pick = "D"
  embark.act(p, items[1])
  eq(nil, vim.uv.fs_stat(dir .. "/foo"))
  eq(true, vim.api.nvim_buf_is_valid(buf))
  eq({ "refresh" }, p.calls)
end)

test("become reopens the query in another picker", function()
  local fake = setup({ become = { { key = "f", source = "files" }, { key = "g", source = "grep", live = true } } })
  local items = { { text = "a" } }
  fake.pick = "b"
  embark.act(h.fake_picker(items), items[1])
  local become = fake.menus[2]
  eq({ "g" }, h.keys(become), "current source is left out")
  become.actions[1].fn()
  h.wait("open", function()
    return h.find(fake.log, "open")
  end)
  eq({ "open", "grep", { query = "q", cwd = "/", live = true } }, h.find(fake.log, "open"))
end)

test("collect: snapshot, remove, reopen, bounded", function()
  local fake = setup({ collect = { max = 2 } })
  local items = { { text = "a" }, { text = "b" }, { text = "c" } }
  local function collect(source)
    fake.log = {}
    fake.pick = "C"
    embark.act(h.fake_picker(items, { source = source }), items[1])
    h.wait("collection", function()
      return h.find(fake.log, "open_collection")
    end)
    return h.find(fake.log, "open_collection")[2]
  end
  collect("one")
  collect("two")
  local c = collect("three")
  eq("three q", c.title)
  eq("snapshot", c.snapshot)
  eq(3, #c.items)

  local p = h.fake_picker(c.items, { collection = c })
  p.marked = { c.items[1], c.items[3] }
  fake.pick = "X"
  embark.act(p, c.items[1])
  eq({ { text = "b" } }, c.items)
  eq(3, #items, "source items untouched")

  local titles
  fake.select = nil
  require("embark.config").adapter.select = function(list, _, on_choice)
    titles = vim.tbl_map(function(x)
      return x.title
    end, list)
    on_choice(list[1])
  end
  fake.log = {}
  embark.collections()
  eq({ "three q", "two q" }, titles)
  eq(c, h.find(fake.log, "open_collection")[2])
end)

test("files: explorer session, single and multi", function()
  local dir = h.tmpdir({ ["a.txt"] = "x", ["b.txt"] = "y", ["sub/c"] = "z" })
  local fake = setup({
    explorer = {
      open = function() end,
      session = function()
        return _G.session
      end,
    },
  })
  local function session(names)
    local left = 0
    _G.session = {
      entries = vim.tbl_map(function(n)
        return { path = dir .. "/" .. n, name = n, is_dir = n == "sub" }
      end, names),
      enter = function() end,
      leave = function()
        left = left + 1
      end,
      refresh = function() end,
      hooks = { before = function() end, after = function() end },
    }
    return function()
      return left
    end
  end
  local left = session({ "a.txt", "sub" })
  fake.pick = "o"
  embark.files()
  eq("Act on 2 entries", fake.menus[1].prompt)
  eq(dir .. "/a.txt", vim.api.nvim_buf_get_name(0))
  eq(1, left())

  session({ "a.txt" })
  fake.pick = "X"
  embark.files()
  eq(1, vim.fn.executable(dir .. "/a.txt"))
  fake.pick = "X"
  embark.files()
  eq(0, vim.fn.executable(dir .. "/a.txt"))
end)

test("missing picker or explorer support only notifies", function()
  local fake = h.fake_adapter()
  fake.picker = nil
  embark.setup({ adapter = fake })
  embark.act({}, {})
  embark.files()
  eq(2, #fake.log)
  eq(0, #fake.menus)
end)
