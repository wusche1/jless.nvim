-- Minimal init for the e2e test: just this plugin, no user config.
vim.opt.rtp:prepend(vim.fn.getcwd())
require("jless").setup({})
