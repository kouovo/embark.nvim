-- Test runner: runs every tests/*_spec.lua, exits non-zero on failure.
vim.o.verbose = 0 -- `-l` sets 1, which makes expand("<cword>") raise on a blank line
local dir = vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, "S").source:sub(2)))
package.path = dir .. "/?.lua;" .. package.path

local failed, passed = 0, 0

function _G.test(name, fn)
  vim.cmd("silent! %bwipeout! | silent! only")
  if vim.env.VERBOSE then
    io.stderr:write(name .. "\n")
  end
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write(("FAIL %s\n%s\n"):format(name, err))
  end
end

local specs = vim.fn.glob(dir .. "/*_spec.lua", true, true)
for _, spec in ipairs(specs) do
  local ok, err = xpcall(dofile, debug.traceback, spec)
  if not ok then
    failed = failed + 1
    io.stderr:write(("FAIL loading %s\n%s\n"):format(spec, err))
  end
end
io.stderr:write(("%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
