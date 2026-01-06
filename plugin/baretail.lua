-- baretail.nvim plugin loader

if vim.g.loaded_baretail then
  return
end
vim.g.loaded_baretail = true

if vim.fn.has("nvim-0.10") ~= 1 then
  vim.notify("baretail.nvim requires Neovim 0.10 or later", vim.log.levels.ERROR)
  return
end

-- Auto-setup for non-lazy.nvim users (deferred to allow lazy.nvim to call setup first)
vim.defer_fn(function()
  if not vim.g.baretail_configured then
    require("baretail").setup()
  end
end, 0)
