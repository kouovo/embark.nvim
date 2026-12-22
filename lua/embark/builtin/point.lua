-- Built-in actions for the thing under the cursor.
local target = require("embark.target")
local ui = require("embark.ui")
local util = require("embark.util")

local HELP_FILETYPES = { lua = true, vim = true, help = true }

local function on_plain_word(ctx)
  return ctx.word ~= "" and not ctx.on_target
end

local function to_binary(n)
  local digits = ""
  repeat
    digits = (n % 2) .. digits
    n = math.floor(n / 2)
  until n == 0
  return "0b" .. digits
end

local function number_acts(add, word)
  local n = tonumber(word)
  if not n or n ~= math.floor(n) or n < 0 or n == math.huge then
    return
  end
  local forms = { tostring(n), ("0x%x"):format(n), ("0o%o"):format(n), to_binary(n) }
  add("#", ("Convert number (%s)"):format(table.concat(forms, " ")), function()
    local acts = {}
    for i, form in ipairs(forms) do
      acts[#acts + 1] = {
        key = tostring(i),
        label = "Replace with " .. form,
        fn = function()
          vim.cmd("normal! ciw" .. form)
        end,
      }
      acts[#acts + 1] = {
        key = "y" .. i,
        label = "Copy " .. form,
        fn = function()
          ui.copy(form)
        end,
      }
    end
    ui.menu("Number " .. word, acts, { hooks = ui.keep_view() })
  end)
end

local function color_acts(add, hex)
  local h = hex:sub(2)
  if #h == 3 then
    h = h:gsub(".", "%0%0")
  end
  local r, g, b = tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16)
  local rgb = ("rgb(%d, %d, %d)"):format(r, g, b)
  add("#", "Copy color as " .. rgb, function()
    ui.copy(rgb)
  end)
end

---@type embark.Provider[]
return {
  {
    name = "url",
    order = 100,
    match = function(ctx)
      return ctx.targets.url
    end,
    acts = function(add, ctx)
      local url = ctx.targets.url.url
      add("x", "Open URL in browser", function()
        vim.ui.open(url)
      end)
      add("y", "Copy URL", function()
        ui.copy(url)
      end)
    end,
  },
  {
    name = "path",
    order = 120,
    match = function(ctx)
      return ctx.targets.path
    end,
    acts = function(add, ctx)
      local path, is_dir = ctx.targets.path.path, ctx.targets.path.is_dir
      add("f", is_dir and "Open directory in explorer" or "Open file", function()
        util.open_path(path, is_dir)
      end)
      if not is_dir then
        add("v", "Open file in vsplit", function()
          vim.cmd.vsplit(vim.fn.fnameescape(path))
        end)
      end
      add("O", is_dir and "Open directory in other window" or "Open file in other window", function()
        util.other_window()
        util.open_path(path, is_dir)
      end)
      add("y", "Copy absolute path", function()
        ui.copy(path)
      end)
    end,
  },
  {
    name = "diagnostics",
    order = 200,
    acts = function(add, ctx)
      local diags = vim.diagnostic.get(ctx.buf, { lnum = ctx.lnum - 1 })
      if #diags == 0 then
        return
      end
      add("e", "Show diagnostic", function()
        vim.diagnostic.open_float({ scope = "line" })
      end)
      add("E", "Copy diagnostic message", function()
        ui.copy(table.concat(
          vim.tbl_map(function(d)
            return d.message
          end, diags),
          "\n"
        ))
      end)
    end,
  },
  {
    name = "literal",
    order = 300,
    acts = function(add, ctx)
      local hex = target.hex_color()
      if hex then
        color_acts(add, hex)
      elseif not ctx.on_target then
        number_acts(add, ctx.word)
      end
    end,
  },
  {
    name = "lsp",
    order = 400,
    match = function(ctx)
      return #vim.lsp.get_clients({ bufnr = ctx.buf }) > 0
    end,
    acts = function(add, ctx)
      local function find(kind)
        return function()
          ui.finder().lsp(kind)
        end
      end
      if on_plain_word(ctx) then
        add("d", "Go to definition", find("definitions"))
        add("R", "Find references", find("references"))
        add("I", "Find implementations", find("implementations"))
        add("t", "Go to type definition", find("type_definitions"))
        add("n", "Rename symbol", function()
          vim.lsp.buf.rename()
        end)
        add("K", "Hover docs", function()
          vim.lsp.buf.hover()
        end)
      end
      add("c", "Code action", function()
        vim.lsp.buf.code_action()
      end)
    end,
  },
  {
    name = "search",
    order = 700,
    match = on_plain_word,
    acts = function(add, ctx)
      local word = ctx.word
      add("g", "Grep project for word", function()
        ui.finder().grep_word(word)
      end)
      add("o", "Occur word in buffer", function()
        ui.finder().lines(word)
      end)
      add("r", "Replace word in buffer", function()
        local pat, sub = vim.fn.escape(word, "\\/.*$^~["), vim.fn.escape(word, [[\/&~]])
        vim.api.nvim_feedkeys(":%s/\\<" .. pat .. "\\>/" .. sub .. "/g" .. vim.keycode("<Left><Left>"), "n", false)
      end)
    end,
  },
  {
    name = "help",
    order = 730,
    match = function(ctx)
      return on_plain_word(ctx) and HELP_FILETYPES[vim.bo[ctx.buf].filetype]
    end,
    acts = function(add, ctx)
      add("H", "Vim :help for word", function()
        vim.cmd.help(ctx.word)
      end)
    end,
  },
  {
    name = "copy",
    order = 750,
    match = on_plain_word,
    acts = function(add, ctx)
      add("w", "Copy word", function()
        ui.copy(ctx.word)
      end)
    end,
  },
}
