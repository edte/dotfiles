-- Standalone Kitty graphics renderer for Markdown headings (no render-markdown.nvim required)
-- Inline images are handled by snacks.image in lua/components/plugins.lua

local heading = require('md_graphics.heading')

local M = {}

local ns = vim.api.nvim_create_namespace('md_graphics')
local augroup = vim.api.nvim_create_augroup('md_graphics', { clear = true })
local attached = {} ---@type table<integer, boolean>

---@param buf? integer
function M.clear(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	if vim.api.nvim_buf_is_valid(buf) then
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	end
end

---@param buf? integer
function M.render(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
		return
	end
	if vim.fn.bufwinid(buf) == -1 then
		return
	end

	M.clear(buf)

	-- Show raw markdown while editing in Insert mode on the current buffer
	if buf == vim.api.nvim_get_current_buf() and vim.api.nvim_get_mode().mode:sub(1, 1) == 'i' then
		return
	end

	local ok, parser = pcall(vim.treesitter.get_parser, buf, 'markdown')
	if not ok or not parser then
		return
	end

	local trees = parser:parse()
	if not trees or not trees[1] then
		return
	end

	heading.render(buf, trees[1]:root(), ns, M.render)
end

---@param buf? integer
function M.attach(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	if not vim.api.nvim_buf_is_valid(buf) or attached[buf] then
		return
	end
	attached[buf] = true

	for _, win in ipairs(vim.fn.win_findbuf(buf)) do
		if vim.api.nvim_win_is_valid(win) and vim.wo[win].conceallevel < 2 then
			vim.wo[win].conceallevel = 2
		end
	end

	vim.api.nvim_create_autocmd({ 'BufEnter', 'TextChanged', 'InsertLeave', 'WinResized' }, {
		group = augroup,
		buffer = buf,
		callback = function()
			M.render(buf)
		end,
	})

	vim.api.nvim_create_autocmd('InsertEnter', {
		group = augroup,
		buffer = buf,
		callback = function()
			M.clear(buf)
		end,
	})

	vim.api.nvim_create_autocmd('BufWipeout', {
		group = augroup,
		buffer = buf,
		callback = function()
			attached[buf] = nil
		end,
	})

	M.render(buf)
end

return M
