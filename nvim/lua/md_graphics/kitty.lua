-- Kitty graphics via Unicode placeholders (Kitty / Rex / tmux passthrough)
-- Rasterize async -> transmit once -> draw as text cells

local M = {}

-- Default cell pixel size; adjust to match your terminal font/zoom
M.CELL_W, M.CELL_H = 19, 42

local PH = '\u{10EEEE}'
local ROW = vim.tbl_map(vim.fn.nr2char, {
	0x0305,
	0x030D,
	0x030E,
	0x0310,
	0x0312,
	0x033D,
	0x033E,
	0x033F,
	0x0346,
	0x034A,
	0x034B,
	0x034C,
	0x0350,
	0x0351,
	0x0352,
	0x0357,
	0x035B,
	0x0363,
	0x0364,
	0x0365,
	0x0366,
	0x0367,
	0x0368,
	0x0369,
	0x036A,
	0x036B,
	0x036C,
	0x036D,
	0x036E,
	0x036F,
	0x0483,
	0x0484,
})
M.MAX_ROWS = #ROW
local ID_BASE = vim.fn.getpid() % 4096 * 4096

local cache = {} ---@type table<string, false|md_graphics.Image>
local next_id = 0

---@param name string
---@return string?
function M.bin(name)
	local path = vim.fn.stdpath('data') .. '/md_graphics/' .. name
	return vim.fn.executable(path) == 1 and path or nil
end

---@param buf integer
---@return integer cols, integer rows
function M.win_size(buf)
	local win = vim.fn.bufwinid(buf)
	local info = vim.fn.getwininfo(win ~= -1 and win or vim.api.nvim_get_current_win())[1]
	return math.max(1, info.width - info.textoff), math.max(1, info.height)
end

local function ui_send(seq)
	if vim.env.TMUX and vim.env.TMUX ~= '' then
		seq = '\27Ptmux;' .. seq:gsub('\27', '\27\27') .. '\27\\'
	end
	vim.api.nvim_ui_send(seq)
end

local function transmit(id, png, cols, rows)
	local data = vim.base64.encode(png)
	for i = 1, #data, 4096 do
		local more = i + 4096 <= #data and 1 or 0
		local ctrl = i == 1 and ('a=T,U=1,f=100,t=d,q=2,i=%d,c=%d,r=%d,m=%d'):format(id, cols, rows, more)
			or ('q=2,m=%d'):format(more)
		ui_send('\27_G' .. ctrl .. ';' .. data:sub(i, i + 4095) .. '\27\\')
	end
end

---@param prefix? string
function M.clear(prefix)
	for key, img in pairs(cache) do
		if not prefix or vim.startswith(key, prefix) then
			if img then
				ui_send(('\27_Ga=d,d=I,i=%d,q=2\27\\'):format(img.id))
			end
			cache[key] = nil
		end
	end
end

local function request(buf, key, cmd, on_ready)
	cache[key] = false
	vim.system(vim.tbl_map(tostring, cmd), {}, function(res)
		vim.schedule(function()
			if cache[key] ~= false then
				return
			end
			if res.code ~= 0 then
				vim.notify_once('md_graphics: ' .. (res.stderr or 'rasterizer failed'), vim.log.levels.WARN)
				return
			end
			local png = res.stdout
			local function u32(i)
				local b1, b2, b3, b4 = png:byte(i, i + 3)
				return ((b1 * 256 + b2) * 256 + b3) * 256 + b4
			end
			local cols = math.max(1, math.floor(u32(17) / M.CELL_W))
			local rows = math.max(1, math.floor(u32(21) / M.CELL_H))
			if rows > #ROW then
				return
			end
			next_id = next_id + 1
			local id = ID_BASE + next_id
			transmit(id, png, cols, rows)
			local img = { id = id, hl = 'MdGraphics' .. id, lines = {} }
			vim.api.nvim_set_hl(0, img.hl, { fg = id })
			for r = 1, rows do
				img.lines[r] = PH .. ROW[r] .. PH:rep(cols - 1)
			end
			cache[key] = img
			if on_ready and vim.api.nvim_buf_is_valid(buf) then
				on_ready(buf)
			end
		end)
	end)
end

---@param buf integer
---@param key string
---@param cmd fun(): any[]
---@param on_ready? fun(buf: integer)
---@return md_graphics.Image?
function M.get(buf, key, cmd, on_ready)
	local img = cache[key]
	if img == nil then
		request(buf, key, cmd(), on_ready)
	end
	return img or nil
end

vim.api.nvim_create_autocmd('ColorScheme', {
	callback = function()
		for _, img in pairs(cache) do
			if img then
				vim.api.nvim_set_hl(0, img.hl, { fg = img.id })
			end
		end
	end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
	callback = function()
		M.clear()
	end,
})

return M
