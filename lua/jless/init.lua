-- jless.nvim: render JSON Lines files through a patched jless, inside nvim.
--
-- The buffer stays in normal mode; only jless's keys are forwarded to the
-- process, so all regular nvim bindings (windows, :bd, leader, macros) keep
-- working. yv/yp/yq/yb resolve against the ORIGINAL file via jq, so you yank
-- real values and real paths, not the preprocessed view.

local M = {}

M.opts = {
  pattern = "*.jsonl", -- files to take over; set false to only use :JlessView
  jless_bin = nil, -- default: bundled build (bin/jless), else `jless` on PATH
  fold_margin = 12, -- columns reserved for indentation when folding long lines
  min_width = 40, -- never fold narrower than this
}

M._restore = {}

-- multiline/long strings -> arrays of width-folded raw lines,
-- numeric lists -> one-line strings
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

  vim.bo[buf].bufhidden = "wipe"
  local yankfile = vim.fn.tempname()
  local width = math.max(M.opts.min_width, vim.api.nvim_win_get_width(0) - M.opts.fold_margin)
  local cmd = string.format("jq --argjson w %d %s %s | %s",
    width, vim.fn.shellescape(jqprog), vim.fn.shellescape(file), vim.fn.shellescape(jless_bin()))
  local chan = vim.fn.jobstart({ "sh", "-c", cmd },
    { term = true, env = { JLESS_YANK_FILE = yankfile } })

  -- no nvim chrome: jless draws its own line numbers and cursor
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = "no"
  vim.wo.foldcolumn = "0"
  vim.wo.statuscolumn = ""

  -- keep the nvim cursor on jless's focused row (the filled arrow)
  local function sync_cursor()
    vim.defer_fn(function()
      if vim.api.nvim_get_current_buf() ~= buf then return end
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for i, l in ipairs(lines) do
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

  local function fwd(keys)
    return function()
      send(keys:rep(vim.v.count1))
      sync_cursor()
    end
  end

  -- R stored a path to return to? replay it as navigation after the reload
  local restore = M._restore[file]
  if restore then
    M._restore[file] = nil
    vim.defer_fn(function()
      local rec = restore:match("^%[(%d+)%]")
      if not rec then return end
      local seq = ("J"):rep(tonumber(rec))
      local prefix = ".[" .. rec .. "]"
      local rest = restore:gsub("^%[%d+%]", "")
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
      if seq ~= "" then send(seq) end
      sync_cursor()
    end, 700)
  end

  -- jless vocabulary; NOT forwarded: <Space> (often leader), ":" (nvim cmdline)
  local keys = {
    "j", "k", "h", "l", "J", "K", "H", "c", "e", "C", "E", ".",
    "gg", "G", "q", "n", "N", "*", "#",
    "yy", "yk", "ys",
  }
  for _, k in ipairs(keys) do
    vim.keymap.set("n", k, fwd(k), { buffer = buf })
  end
  vim.keymap.set("n", "<CR>", fwd(" "), { buffer = buf }) -- toggle fold (jless Space)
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

  -- yv/yp/yq/yb resolve against the ORIGINAL file: ask jless for the cursor
  -- path, validate it with jq on the source (stripping the view's line index
  -- when the original field is a plain string)
  local function resolve_original(cb)
    os.remove(yankfile)
    send("yp")
    local tries = 0
    local function poll()
      local f = io.open(yankfile)
      if not f then
        tries = tries + 1
        if tries < 12 then return vim.defer_fn(poll, 100) end
        return vim.notify("jless wrote no path — stale view? press R to reload it",
          vim.log.levels.ERROR)
      end
      local path = f:read("*a")
      f:close()
      local jqpath = path:match("^%[") and ("." .. path) or (".[0]" .. path)
      local function jqget(p)
        local out = vim.fn.system({ "jq", "-rs", p, file })
        if vim.v.shell_error ~= 0 or out == "null\n" then return nil end
        return out
      end
      local raw = jqget(jqpath)
      if not raw then
        jqpath = jqpath:gsub("%[%d+%]$", "")
        raw = jqget(jqpath)
      end
      if not raw then
        return vim.notify("jq found nothing at " .. jqpath .. " in " .. file,
          vim.log.levels.ERROR)
      end
      cb(jqpath, raw)
    end
    vim.defer_fn(poll, 100)
  end

  local function clip(text, msg)
    if pcall(vim.fn.setreg, "+", text) then
      vim.notify(msg)
    else
      vim.notify("no clipboard provider — see :h clipboard", vim.log.levels.WARN)
    end
  end
  vim.keymap.set("n", "yv", function()
    resolve_original(function(jqpath, raw)
      clip((raw:gsub("\n$", "")), "Copied raw value at " .. jqpath)
    end)
  end, { buffer = buf })
  for _, lhs in ipairs({ "yp", "yq" }) do
    vim.keymap.set("n", lhs, function()
      resolve_original(function(jqpath)
        clip(jqpath, "Copied path " .. jqpath)
      end)
    end, { buffer = buf })
  end
  vim.keymap.set("n", "yb", function()
    resolve_original(function(jqpath)
      local py = jqpath:gsub("%.([%w_]+)", '["%1"]'):gsub("^%.", "")
      clip(py, "Copied python-style path " .. py)
    end)
  end, { buffer = buf })

  -- R: re-render at the current window width, returning to the focused node
  vim.keymap.set("n", "R", function()
    os.remove(yankfile)
    send("yp")
    vim.defer_fn(function()
      local f = io.open(yankfile)
      if f then
        local path = f:read("*a")
        f:close()
        if path:match("^%[") then M._restore[file] = path end
      end
      vim.fn.jobstop(chan)
      vim.defer_fn(function() vim.cmd.edit(vim.fn.fnameescape(file)) end, 150)
    end, 300)
  end, { buffer = buf })

  vim.api.nvim_create_autocmd("TermClose", {
    buffer = buf,
    once = true,
    callback = function()
      vim.schedule(function() pcall(vim.api.nvim_buf_delete, buf, { force = true }) end)
    end,
  })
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
