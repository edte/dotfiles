-- 在 tmux 中，仅处理同一 pane 内进出/挂起/恢复 nvim 时的状态栏同步；
-- 跨 pane / 窗口 / 会话切换交给 tmux 自身 hook，避免多 nvim 竞态和切出终端抖动。

local tmux = vim.env.TMUX
local pane = vim.env.TMUX_PANE
if not tmux or tmux == "" or not pane or pane == "" then
	return
end

local function set_tmux_status(status, sync)
	local cmd = {
		"tmux",
		"if-shell",
		"-t",
		pane,
		"-F",
		"#{&&:#{pane_active},#{window_active}}",
		("set -t %s status %s"):format(pane, status),
	}

	if sync then
		vim.fn.system(cmd)
	else
		vim.system(cmd)
	end
end

Autocmd({ "VimEnter", "VimResume" }, {
	group = GroupId("tmux-status-off", { clear = true }),
	callback = function()
		set_tmux_status("off", false)
	end,
})

Autocmd({ "VimLeavePre", "VimSuspend" }, {
	group = GroupId("tmux-status-on", { clear = true }),
	callback = function()
		set_tmux_status("on", true)
	end,
})
