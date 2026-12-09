-- Inline local images using Neovim extmarks + Kitty graphics

local kitty = require('md_graphics.kitty')

local M = {}

local BIN = kitty.bin('image')
local KEY = 'image\0'
local RADIUS = 40

local query = vim.treesitter.query.parse('markdown_inline', '(image (link_destination) @dest)')

---@param buf integer
---@param dest string
---@return string?
local function resolve(buf, dest)
	dest = dest:gsub('^<(.*)>$', '%1')
	if dest:match('^%a[%w+.-]*:') then
		return
	end
	local path = vim.fs.normalize(vim.uri_decode(dest))
	if path:sub(1, 1) == '/' then
		return path
	end
	return vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(buf)), path)
end

---@param buf integer
---@param root TSNode
---@param ns integer
---@param on_ready? fun(buf: integer)
function M.render(buf, root, ns, on_ready)
	if not BIN then
		return
	end
	local cols, height = kitty.win_size(buf)
	local rows = math.max(1, math.min(kitty.MAX_ROWS, math.floor(height / 2)))
	for _, node in query:iter_captures(root, buf) do
		local path = resolve(buf, vim.treesitter.get_node_text(node, buf))
		local stat = path and vim.uv.fs_stat(path)
		if stat and stat.type == 'file' then
			local key = KEY .. table.concat({ path, stat.mtime.sec, stat.mtime.nsec, cols, rows }, '\0')
			local img = kitty.get(buf, key, function()
				return {
					BIN,
					path,
					cols * kitty.CELL_W,
					rows * kitty.CELL_H,
					kitty.CELL_W,
					kitty.CELL_H,
					RADIUS,
				}
			end, on_ready)
			if img then
				local lines = {}
				for r, placeholder in ipairs(img.lines) do
					lines[r] = { { '', 'Normal' }, { placeholder, img.hl } }
				end
				local _, _, end_row = node:parent():range()
				if end_row + 1 < vim.api.nvim_buf_line_count(buf) then
					vim.api.nvim_buf_set_extmark(buf, ns, end_row + 1, 0, {
						virt_lines = lines,
						virt_lines_above = true,
					})
				else
					vim.api.nvim_buf_set_extmark(buf, ns, end_row, 0, {
						virt_lines = lines,
					})
				end
			end
		end
	end
end

return M
