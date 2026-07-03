-- jless.nvim: read JSON Lines files as humans, inside nvim.
-- See README.md; the interaction lives in view.lua, the jq transform in
-- preprocess.lua, original-file yanks in yank.lua, R-position-restore in
-- restore.lua.
local M = {}

M.opts = {
  pattern = "*.jsonl", -- files to take over; set false to only use :JlessView
  jless_bin = nil, -- default: bundled build (bin/jless), else `jless` on PATH
  fold_margin = 12, -- columns reserved for indentation when folding long lines
  min_width = 40, -- never fold narrower than this
}

local function plugin_root()
  local src = debug.getinfo(1, "S").source:sub(2)
  return vim.fn.fnamemodify(src, ":h:h:h")
end

local function jless_bin()
  if M.opts.jless_bin then return M.opts.jless_bin end
  local bundled = plugin_root() .. "/bin/jless"
  if vim.fn.executable(bundled) == 1 then return bundled end
  return "jless"
end

function M.view(file, buf)
  for _, dep in ipairs({ "jq", jless_bin() }) do
    if vim.fn.executable(dep) == 0 then
      return vim.notify("jless.nvim: `" .. dep .. "` not found (build with build.sh?)",
        vim.log.levels.ERROR)
    end
  end
  require("jless.view").open(file, buf, M.opts, jless_bin())
end

function M.setup(opts)
  M.opts = vim.tbl_deep_extend("force", M.opts, opts or {})
  if M.opts.pattern then
    vim.api.nvim_create_autocmd("BufReadCmd", {
      group = vim.api.nvim_create_augroup("jless_nvim", { clear = true }),
      pattern = M.opts.pattern,
      callback = function(ev)
        M.view(vim.fn.fnamemodify(ev.file, ":p"), ev.buf)
      end,
    })
  end
  vim.api.nvim_create_user_command("JlessView", function(a)
    vim.cmd.enew()
    M.view(vim.fn.fnamemodify(a.args, ":p"), vim.api.nvim_get_current_buf())
  end, { nargs = 1, complete = "file" })
end

return M
