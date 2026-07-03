-- Turn a yanked jless path (e.g. `[3].monitor_cot.models`) into the key
-- sequence that navigates a freshly opened, fully expanded jless back to that
-- node: J down to the record, then for each component `l` (first child)
-- followed by J times the component's sibling index. For object keys the
-- index comes from the original file's key order via jq.
local M = {}

function M.key_sequence(path, file)
  local rec = path:match("^%[(%d+)%]")
  if not rec then return "" end
  local seq = ("J"):rep(tonumber(rec))
  local prefix = ".[" .. rec .. "]"
  local rest = path:gsub("^%[%d+%]", "")
  local pos = 1
  while pos <= #rest do
    local key = rest:match("^%.([%w_]+)", pos)
    local qkey = not key and rest:match('^%["([^"]-)"%]', pos)
    local idx = not key and not qkey and rest:match("^%[(%d+)%]", pos)
    if key or qkey then
      local k = key or qkey
      local out = vim.fn.system({ "jq", "-rs",
        prefix .. " | keys_unsorted | index(" .. vim.json.encode(k) .. ")", file })
      local n = tonumber(out)
      if not n then break end -- fall back to however deep we got
      seq = seq .. "l" .. ("J"):rep(n)
      prefix = prefix .. "[" .. vim.json.encode(k) .. "]"
      pos = pos + (key and (#k + 1) or (#qkey + 4))
    elseif idx then
      seq = seq .. "l" .. ("J"):rep(tonumber(idx))
      prefix = prefix .. "[" .. idx .. "]"
      pos = pos + #idx + 2
    else
      break
    end
  end
  return seq
end

return M
