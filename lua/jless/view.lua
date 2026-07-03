-- The jsonl view: a terminal buffer running the patched jless that stays in
-- nvim normal mode. Only jless's vocabulary is forwarded to the process, so
-- every other binding (windows, :bd, leader, macros) keeps working.
local preprocess = require("jless.preprocess")
local restore = require("jless.restore")
local yank = require("jless.yank")

local M = {}

M._restore = {}

-- keys forwarded verbatim; NOT forwarded: <Space> (often leader), ":" (cmdline),
-- H/L (commonly prev/next buffer)
local FORWARD = {
  "j", "k", "h", "l", "J", "K", "c", "e", "C", "E", ".",
  "gg", "G", "q", "n", "N", "*", "#",
  "yy", "yk", "ys",
}

function M.open(file, buf, opts, jless_bin)
  local width = math.max(opts.min_width, vim.api.nvim_win_get_width(0) - opts.fold_margin)
  local yankfile = vim.fn.tempname()
  -- -N: no jless line numbers — nvim's number column applies instead, since
  -- the nvim cursor is kept on the focused row
  local chan = vim.fn.jobstart(
    { "sh", "-c", preprocess.command(file, width, jless_bin) .. " -N" },
    { term = true, env = { JLESS_YANK_FILE = yankfile } })

  -- the terminal buffer gets named after its command ("sh…"); call it by the file
  local termname = vim.api.nvim_buf_get_name(buf)
  if pcall(vim.api.nvim_buf_set_name, buf, file) then
    for _, b in ipairs(vim.api.nvim_list_bufs()) do -- drop the rename leftover
      if b ~= buf and vim.api.nvim_buf_get_name(b) == termname then
        vim.api.nvim_buf_delete(b, { force = true })
      end
    end
  end

  -- keep the nvim cursor on jless's focused row (the filled arrow)
  local function sync_cursor()
    vim.defer_fn(function()
      if vim.api.nvim_get_current_buf() ~= buf then return end
      for i, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        if l:find("▶", 1, true) or l:find("▼", 1, true) then
          pcall(vim.api.nvim_win_set_cursor, 0, { i, 0 })
          return
        end
      end
    end, 60)
  end

  local function send(keys)
    local ok = pcall(vim.fn.chansend, chan, keys)
    if not ok then vim.notify("jless is gone — reload with :e", vim.log.levels.WARN) end
    return ok
  end

  local ctx = { buf = buf, file = file, yankfile = yankfile, send = send }

  local function fwd(keys)
    return function()
      send(keys:rep(vim.v.count1))
      sync_cursor()
    end
  end

  for _, k in ipairs(FORWARD) do
    vim.keymap.set("n", k, fwd(k), { buffer = buf })
  end
  vim.keymap.set("n", "<CR>", fwd(" "), { buffer = buf }) -- toggle fold (jless Space)
  vim.keymap.set("n", "-", fwd("H"), { buffer = buf }) -- focus parent (jless H)
  vim.keymap.set("n", "<Esc>", fwd("\27"), { buffer = buf }) -- cancel jless search
  vim.keymap.set("n", "<C-d>", fwd("\4"), { buffer = buf })
  vim.keymap.set("n", "<C-u>", fwd("\21"), { buffer = buf })
  vim.keymap.set("t", "<Esc><Esc>", [[<C-\><C-n>]], { buffer = buf })

  -- search: jless reads the query via a separate tty reader, so the query
  -- must arrive after the prompt is open
  for _, s in ipairs({ "/", "?" }) do
    vim.keymap.set("n", s, function()
      local q = vim.fn.input(s)
      if q ~= "" then
        send(s)
        vim.defer_fn(function()
          send(q .. "\r")
          sync_cursor()
        end, 100)
      end
    end, { buffer = buf })
  end

  yank.attach(ctx)

  -- R: re-render at the current window width, returning to the focused node
  -- (if the process is too dead to report one, restart anyway)
  vim.keymap.set("n", "R", function()
    yank.request_path(ctx, function(path)
      if path and path:match("^%[") then M._restore[file] = path end
      vim.fn.jobstop(chan)
      vim.defer_fn(function() vim.cmd.edit(vim.fn.fnameescape(file)) end, 150)
    end)
  end, { buffer = buf })

  -- coming back from an R? replay the stored path once jless is up
  local stored = M._restore[file]
  if stored then
    M._restore[file] = nil
    vim.defer_fn(function()
      local seq = restore.key_sequence(stored, file)
      if seq ~= "" then send(seq) end
      sync_cursor()
    end, 700)
  end

  vim.api.nvim_create_autocmd("TermClose", {
    buffer = buf,
    once = true,
    callback = function()
      vim.schedule(function() pcall(vim.api.nvim_buf_delete, buf, { force = true }) end)
    end,
  })
end

return M
