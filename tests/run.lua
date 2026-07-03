-- Unit tests. Run from the repo root with:  nvim -l tests/run.lua
-- No test framework: nvim itself is the lua runtime, jq does the data work.
vim.opt.rtp:prepend(".")

local failed = 0
local function eq(got, want, name)
  if got == want then
    print("ok   " .. name)
  else
    failed = failed + 1
    print(("FAIL %s\n  want: %s\n  got:  %s"):format(name, vim.inspect(want), vim.inspect(got)))
  end
end

local fixture = "tests/fixtures/sample.jsonl"

-- ── preprocess: the jq transform (pipe to cat instead of jless) ─────────────
local preprocess = require("jless.preprocess")
local out = vim.fn.system({ "sh", "-c", preprocess.command(fixture, 40, "cat") })
eq(vim.v.shell_error, 0, "preprocess jq program runs")
eq(out:find("1 2 3", 1, true) ~= nil, true, "numeric lists compact to one line")
eq(out:find('"line one"', 1, true) ~= nil, true, "multiline strings split into line arrays")
eq(out:find("\\n", 1, true) == nil, true, "no escaped newlines survive")
local maxlen = 0
for line in out:gmatch("[^\n]+") do maxlen = math.max(maxlen, #line) end
eq(maxlen <= 40 + 12, true, "long lines are folded (max seen: " .. maxlen .. ")")

-- ── restore: path -> key sequence replay ────────────────────────────────────
local restore = require("jless.restore")
eq(restore.key_sequence("[2]", fixture), "JJ", "record index becomes J presses")
eq(restore.key_sequence("[1].text", fixture), "JlJ", "object key uses its position in the record")
eq(restore.key_sequence("[0].nested.a", fixture), "lJJJl", "nested keys descend with l")
eq(restore.key_sequence('[0].nested["a-b"]', fixture), "lJJJlJ", "non-identifier keys (quoted form)")
eq(restore.key_sequence("[1].text[2]", fixture), "JlJlJJ", "array components use the plain index")
eq(restore.key_sequence(".no.record.index", fixture), "", "non-record paths degrade to empty")
eq(restore.key_sequence("[0].missing_key", fixture), "", "unknown keys degrade to the record")

os.exit(failed == 0 and 0 or 1)
