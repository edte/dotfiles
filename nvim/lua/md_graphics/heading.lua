-- Scaled gradient headings using Neovim extmarks + Kitty graphics
-- H1-H3: Kitty images; H4-H6 (and fallback while rendering): per-character gradient

local kitty = require('md_graphics.kitty')

local M = {}

local FONT = 'JetBrainsMapleMono-Bold'
local LINE_CELLS = { 3, 2, 1.5 }
local GRADIENT = { 3, 4, 5, 6, 1, 2 }
local STEPS = 16
local BIN = kitty.bin('heading')
local KEY = 'heading\0'

local query = vim.treesitter.query.parse('markdown', '(atx_heading) @h')

local function colors()
	local function fg(group)
		return vim.api.nvim_get_hl(0, { name = group, link = false }).fg
	end
	local stops = {}
	for i, level in ipairs(GRADIENT) do
		stops[i] = fg('@markup.heading.' .. level) or fg('Title') or 0x8be9fd
	end
	return stops
end

local function define_gradient()
	local stops = colors()
	for k = 0, STEPS - 1 do
		local p = k / (STEPS - 1) * (#stops - 1)
		local i = math.min(math.floor(p), #stops - 2)
		local a, b, t, c = stops[i + 1], stops[i + 2], p - i, 0
		for shift = 16, 0, -8 do
			local x = bit.band(bit.rshift(a, shift), 255)
			local y = bit.band(bit.rshift(b, shift), 255)
			c = c * 256 + math.floor(x + (y - x) * t + 0.5)
		end
		vim.api.nvim_set_hl(0, 'ScaledHeading' .. k, { fg = c, bold = true })
	end
end

---@param buf integer
---@param root TSNode
---@param ns integer
---@param on_ready? fun(buf: integer)
function M.render(buf, root, ns, on_ready)
	local max_w = kitty.win_size(buf) * kitty.CELL_W
	for _, node in query:iter_captures(root, buf) do
		local content = node:field('heading_content')[1]
		if content then
			local row, sc = node:child(0):range()
			local _, cs = content:range()
			local level = tonumber(node:child(0):type():match('%d'))
			local text = vim.treesitter.get_node_text(content, buf):gsub('%s+#+%s*$', '')
			local img
			if BIN and level and level <= #LINE_CELLS then
				local plain = text:gsub('%[(.-)%]%b()', '%1'):gsub('[*`]', '')
				img = kitty.get(buf, KEY .. level .. '\0' .. max_w .. '\0' .. plain, function()
					local cmd = {
						BIN,
						plain,
						FONT,
						LINE_CELLS[level] * kitty.CELL_H,
						max_w,
						kitty.CELL_W,
						kitty.CELL_H,
					}
					for _, c in ipairs(colors()) do
						cmd[#cmd + 1] = ('#%06x'):format(c)
					end
					return cmd
				end, on_ready)
			end
			if img then
				local pad, lines = (' '):rep(sc), {}
				for r, placeholder in ipairs(img.lines) do
					lines[r] = { { pad, 'Normal' }, { placeholder, img.hl } }
				end
				if row + 1 < vim.api.nvim_buf_line_count(buf) then
					-- Hide the source line and place virt_lines above the next line;
					-- Neovim hides virt_lines attached directly to a concealed line.
					vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
						end_row = row,
						conceal_lines = '',
					})
					vim.api.nvim_buf_set_extmark(buf, ns, row + 1, 0, {
						virt_lines = lines,
						virt_lines_above = true,
					})
				else
					local line_text = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ''
					vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
						end_col = #line_text,
						conceal = '',
						virt_lines = lines,
					})
				end
			else
				vim.api.nvim_buf_set_extmark(buf, ns, row, sc, {
					end_col = cs,
					conceal = '',
				})
				local pos = vim.str_utf_pos(text)
				pos[#pos + 1] = #text + 1
				local n = #pos - 1
				for i = 1, n do
					local k = n > 1 and math.floor((i - 1) * (STEPS - 1) / (n - 1) + 0.5) or 0
					vim.api.nvim_buf_set_extmark(buf, ns, row, cs + pos[i] - 1, {
						end_col = cs + pos[i + 1] - 1,
						hl_group = 'ScaledHeading' .. k,
					})
				end
			end
		end
	end
end

define_gradient()
vim.api.nvim_create_autocmd('ColorScheme', {
	callback = function()
		kitty.clear(KEY)
		define_gradient()
	end,
})

return M
