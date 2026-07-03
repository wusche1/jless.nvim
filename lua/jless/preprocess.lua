-- jq preprocessing that makes records readable in jless:
-- multiline/long strings -> arrays of width-folded raw lines,
-- numeric lists -> one-line strings.
local M = {}

local jqprog = [=[
def fold: split(" ") | reduce .[] as $word ([""];
  if (.[-1] | length) + ($word | length) + 1 <= $w
  then .[:-1] + [(if .[-1] == "" then $word else .[-1] + " " + $word end)]
  else . + [$word] end);
walk(
  if type == "string" and (contains("\n") or length > $w)
  then [split("\n")[] | if length > $w then fold[] else . end]
  elif type == "array" and length > 0 and all(.[]; type == "number") then (map(tostring) | join(" "))
  else . end)
]=]

-- shell command rendering `file` into a jless view folded to `width` columns
function M.command(file, width, jless_bin)
  return string.format("jq --argjson w %d %s %s | %s",
    width, vim.fn.shellescape(jqprog), vim.fn.shellescape(file), vim.fn.shellescape(jless_bin))
end

return M
