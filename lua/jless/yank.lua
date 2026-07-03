-- Yanks that resolve against the ORIGINAL file rather than the folded view.
-- jless mirrors every yank to $JLESS_YANK_FILE (see patches/); we request the
-- cursor path with "yp", read it from that side channel, and validate it with
-- jq on the source file.
local M = {}

-- ask jless for the focused path; cb(raw_path), or cb(nil) if none arrives
function M.request_path(ctx, cb)
  os.remove(ctx.yankfile)
  ctx.send("yp")
  local tries = 0
  local function poll()
    local f = io.open(ctx.yankfile)
    if not f then
      tries = tries + 1
      if tries < 12 then return vim.defer_fn(poll, 100) end
      return cb(nil)
    end
    local path = f:read("*a")
    f:close()
    cb(path)
  end
  vim.defer_fn(poll, 100)
end

-- resolve the focused node in the original file; cb(jqpath, raw_value).
-- The view splits long strings into line arrays, so when the exact path
-- misses, retry without the trailing line index.
local function resolve(ctx, cb)
  M.request_path(ctx, function(path)
    if not path then
      return vim.notify("jless wrote no path — stale view? press R to reload it",
        vim.log.levels.ERROR)
    end
    local jqpath = path:match("^%[") and ("." .. path) or (".[0]" .. path)
    local function jqget(p)
      local out = vim.fn.system({ "jq", "-rs", p, ctx.file })
      if vim.v.shell_error ~= 0 or out == "null\n" then return nil end
      return out
    end
    local raw = jqget(jqpath)
    if not raw then
      jqpath = jqpath:gsub("%[%d+%]$", "")
      raw = jqget(jqpath)
    end
    if not raw then
      return vim.notify("jq found nothing at " .. jqpath .. " in " .. ctx.file,
        vim.log.levels.ERROR)
    end
    cb(jqpath, raw)
  end)
end

local function clip(text, msg)
  if pcall(vim.fn.setreg, "+", text) then
    vim.notify(msg)
  else
    vim.notify("no clipboard provider — see :h clipboard", vim.log.levels.WARN)
  end
end

function M.attach(ctx)
  vim.keymap.set("n", "yv", function()
    resolve(ctx, function(jqpath, raw)
      clip((raw:gsub("\n$", "")), "Copied raw value at " .. jqpath)
    end)
  end, { buffer = ctx.buf })
  for _, lhs in ipairs({ "yp", "yq" }) do
    vim.keymap.set("n", lhs, function()
      resolve(ctx, function(jqpath)
        clip(jqpath, "Copied path " .. jqpath)
      end)
    end, { buffer = ctx.buf })
  end
  vim.keymap.set("n", "yb", function()
    resolve(ctx, function(jqpath)
      local py = jqpath:gsub("%.([%w_]+)", '["%1"]'):gsub("^%.", "")
      clip(py, "Copied python-style path " .. py)
    end)
  end, { buffer = ctx.buf })
end

return M
