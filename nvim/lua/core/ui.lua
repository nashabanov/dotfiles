-- Let floating windows use the terminal background through the transparent theme.
vim.opt.winblend = 0
vim.opt.pumblend = 0
vim.opt.fillchars = {
	vert = " ",
	eob = " ",
	fold = " ",
}

vim.diagnostic.config({
	virtual_text = true,
	float = { border = "rounded" },
	severity_sort = true,
	signs = {
		text = {
			[vim.diagnostic.severity.ERROR] = " ",
			[vim.diagnostic.severity.WARN] = " ",
			[vim.diagnostic.severity.INFO] = " ",
			[vim.diagnostic.severity.HINT] = "󰌵 ",
		},
	},
})
