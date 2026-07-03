-- Minimal init for the e2e test: just this plugin, no user config.
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.number = true -- the test asserts on nvim's number column next to jless rows
require("jless").setup({})
