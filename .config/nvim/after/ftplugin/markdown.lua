vim.opt_local.linebreak = true
vim.opt_local.spell = true
vim.opt_local.spelllang = 'en_ca'
vim.opt_local.wrap = true

vim.keymap.set('n', '<leader>um', function()
  require('extensions.mddog').toggle()
end, { buffer = true, desc = 'Toggle mddog preview' })
