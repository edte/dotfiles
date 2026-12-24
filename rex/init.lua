-- Rex configuration migrated from tmux, zellij, Ghostty, and kitty

-- User preference:
--   ctrl+l -> Go to Anything (cross-session search, matching tmux-fzf switch_window.sh)
--   ctrl+h -> Toggle between current and previous pane/window across sessions (matching tmux-fzf last_window.sh)
local last_nav = { dir = nil, back_from = nil }

local function ctx_key(ctx)
  if not ctx then
    return ""
  end
  return table.concat({
    tostring(ctx.session_id or ""),
    tostring(ctx.window_id or ""),
    tostring(ctx.block_id or ""),
  }, ":")
end

rex.action{
  name  = "toggle_last_window",
  title = "Toggle Between Current and Previous Pane",
  run   = function(ctx)
    local here = ctx_key(ctx)
    if last_nav.dir == "back" and here ~= "" and here ~= last_nav.back_from then
      last_nav.dir = "forward"
      rex.client.queue("client.navigate.forward")
    else
      last_nav.dir = "back"
      last_nav.back_from = here
      rex.client.queue("client.navigate.back")
    end
  end,
}

rex.bind("ctrl+l", "pane.go_to")
rex.bind("ctrl+h", "toggle_last_window")

-- Helper action for zellij bindings that run an action and return to normal mode
rex.action{
  name  = "then_normal",
  title = "Run an action and return to normal mode",
  args  = { action = "string", args = "object?" },
  run   = function(ctx, args)
    rex.client.queue(args.action, args.args or {})
    rex.client.queue("client.mode.exit_all")
  end,
}

-- ============================================================================
-- kitty
-- ============================================================================
local function collect_git_branches(text, seen, list)
  if type(text) ~= "string" then
    return
  end
  local found = {}
  for branch in text:gmatch("feature/%d%d%d%d%d%d+/%d%d%d%d%d%d+[-_a-zA-Z0-9]+") do
    found[#found + 1] = branch
  end
  -- Reverse so matches closest to the bottom/cursor appear first
  for i = #found, 1, -1 do
    local branch = found[i]
    if not seen[branch] then
      seen[branch] = true
      list[#list + 1] = branch
    end
  end
end

rex.action{
  name  = "pick_git_branch",
  title = "Pick Git Branch (Copy to Clipboard)",
  run   = function(ctx)
    if not ctx or not ctx.session_id or not ctx.block_id then
      rex.log("pick_git_branch: missing session_id or block_id")
      return
    end

    local seen = {}
    local branches = {}

    local active, err = rex.call("com.superlogical.terminal.format", {
      session_id = ctx.session_id,
      block_id   = ctx.block_id,
      format     = "plain",
      unwrap     = true,
      area       = { from = { tag = "active", x = 0, y = 0 } },
    })
    if err then
      rex.log("pick_git_branch: active format failed: " .. tostring(err))
    elseif active then
      collect_git_branches(active.content, seen, branches)
    end

    if #branches == 0 then
      local all, err2 = rex.call("com.superlogical.terminal.format", {
        session_id = ctx.session_id,
        block_id   = ctx.block_id,
        format     = "plain",
        unwrap     = true,
        max_bytes  = 65536,
      })
      if err2 then
        rex.log("pick_git_branch: scrollback format failed: " .. tostring(err2))
      elseif all then
        collect_git_branches(all.content, seen, branches)
      end
    end

    if #branches == 0 then
      rex.log("pick_git_branch: no matching feature branch found")
      return
    end

    local chosen = rex.ui.pick{
      title       = "Select Git Branch to Copy",
      placeholder = "Filter feature/<id>/<id>-...",
      items       = branches,
    }
    if not chosen or chosen == "" then
      return
    end

    local res = rex.exec({ "pbcopy" }, { stdin = chosen })
    if not res or not res.ok then
      rex.log("pick_git_branch: pbcopy failed: " .. tostring(res and res.stderr or "unknown error"))
    end
  end,
}

rex.bind("ctrl+g", "pick_git_branch")

-- ============================================================================
-- tmux (prefix: ctrl+b)
-- ============================================================================
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })
rex.bind("ctrl+b>r", "client.config.reload")
rex.bind("ctrl+b>ctrl+t", "session.new")
rex.bind("ctrl+b>s", "session.switch")
rex.bind("ctrl+b>shift+4", "session.rename")
rex.bind("ctrl+b>t", "client.tab.new")
rex.bind("ctrl+b>i", "client.tab.move.backward")
rex.bind("ctrl+b>o", "client.tab.move.forward")
rex.bind("ctrl+b>w", "pane.go_to")
rex.bind("ctrl+b>v", "pane.split", { direction = "right" })
rex.bind("ctrl+b>c", "pane.close")
rex.bind("ctrl+b>m", "pane.zoom")
rex.bind("ctrl+b>enter", "pane.copy_mode.enter")
rex.bind("ctrl+y", "pane.copy_mode.enter")

rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+b>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("ctrl+b>h", "pane.focus", { direction = "left" })
rex.bind("repeat/h", "pane.focus", { direction = "left" })
rex.bind("ctrl+b>j", "pane.focus", { direction = "down" })
rex.bind("repeat/j", "pane.focus", { direction = "down" })
rex.bind("ctrl+b>k", "pane.focus", { direction = "up" })
rex.bind("repeat/k", "pane.focus", { direction = "up" })
rex.bind("ctrl+b>l", "pane.focus", { direction = "right" })
rex.bind("repeat/l", "pane.focus", { direction = "right" })

-- ============================================================================
-- zellij
-- ============================================================================

-- Normal (no mode active)
rex.bind("ctrl+t", "client.tab.new")
rex.bind("alt+n", "pane.split.auto")
rex.bind("alt+h", "pane.focus", { direction = "left" })
rex.bind("alt+left", "pane.focus", { direction = "left" })
rex.bind("alt+l", "pane.focus", { direction = "right" })
rex.bind("alt+right", "pane.focus", { direction = "right" })
rex.bind("alt+j", "pane.focus", { direction = "down" })
rex.bind("alt+down", "pane.focus", { direction = "down" })
rex.bind("alt+k", "pane.focus", { direction = "up" })
rex.bind("alt+up", "pane.focus", { direction = "up" })

rex.bind("ctrl+p", "client.mode.enter", { name = "pane" })
rex.bind("ctrl+n", "client.mode.enter", { name = "resize" })
rex.bind("ctrl+s", "client.mode.enter", { name = "scroll" })

-- Modes
local zellij_modes = { "resize", "pane", "move", "tab", "scroll", "search" }
for _, m in ipairs(zellij_modes) do
  rex.mode(m, { exclusive = true })
  -- shared_except "normal" "locked"
  rex.bind(m .. "/enter", "client.mode.exit")
  rex.bind(m .. "/esc", "client.mode.exit")
  -- shared_except "locked"
  rex.bind(m .. "/alt+n", "pane.split.auto")
  rex.bind(m .. "/alt+h", "pane.focus", { direction = "left" })
  rex.bind(m .. "/alt+left", "pane.focus", { direction = "left" })
  rex.bind(m .. "/alt+l", "pane.focus", { direction = "right" })
  rex.bind(m .. "/alt+right", "pane.focus", { direction = "right" })
  rex.bind(m .. "/alt+j", "pane.focus", { direction = "down" })
  rex.bind(m .. "/alt+down", "pane.focus", { direction = "down" })
  rex.bind(m .. "/alt+k", "pane.focus", { direction = "up" })
  rex.bind(m .. "/alt+up", "pane.focus", { direction = "up" })
  -- shared_except "pane" "locked"
  if m ~= "pane" then
    rex.bind(m .. "/ctrl+p", "client.mode.enter", { name = "pane" })
  end
  -- shared_except "resize" "locked"
  if m ~= "resize" then
    rex.bind(m .. "/ctrl+n", "client.mode.enter", { name = "resize" })
  end
  -- shared_except "scroll" "locked"
  if m ~= "scroll" then
    rex.bind(m .. "/ctrl+s", "client.mode.enter", { name = "scroll" })
  end
end

-- resize mode
rex.bind("resize/h", "pane.resize", { direction = "left" })
rex.bind("resize/left", "pane.resize", { direction = "left" })
rex.bind("resize/j", "pane.resize", { direction = "down" })
rex.bind("resize/down", "pane.resize", { direction = "down" })
rex.bind("resize/k", "pane.resize", { direction = "up" })
rex.bind("resize/up", "pane.resize", { direction = "up" })
rex.bind("resize/l", "pane.resize", { direction = "right" })
rex.bind("resize/right", "pane.resize", { direction = "right" })
rex.bind("resize/shift+h", "pane.resize", { direction = "left", amount = -1 })
rex.bind("resize/shift+j", "pane.resize", { direction = "down", amount = -1 })
rex.bind("resize/shift+k", "pane.resize", { direction = "up", amount = -1 })
rex.bind("resize/shift+l", "pane.resize", { direction = "right", amount = -1 })

-- pane mode
rex.bind("pane/h", "pane.focus", { direction = "left" })
rex.bind("pane/left", "pane.focus", { direction = "left" })
rex.bind("pane/l", "pane.focus", { direction = "right" })
rex.bind("pane/right", "pane.focus", { direction = "right" })
rex.bind("pane/j", "pane.focus", { direction = "down" })
rex.bind("pane/down", "pane.focus", { direction = "down" })
rex.bind("pane/k", "pane.focus", { direction = "up" })
rex.bind("pane/up", "pane.focus", { direction = "up" })
rex.bind("pane/p", "pane.focus_next")
rex.bind("pane/n", "then_normal", { action = "pane.split.auto" })
rex.bind("pane/d", "then_normal", { action = "pane.split", args = { direction = "down" } })
rex.bind("pane/r", "then_normal", { action = "pane.split", args = { direction = "right" } })
rex.bind("pane/x", "then_normal", { action = "pane.close" })
rex.bind("pane/f", "then_normal", { action = "pane.zoom" })

-- move mode
rex.bind("move/h", "pane.move", { direction = "left" })
rex.bind("move/left", "pane.move", { direction = "left" })
rex.bind("move/j", "pane.move", { direction = "down" })
rex.bind("move/down", "pane.move", { direction = "down" })
rex.bind("move/k", "pane.move", { direction = "up" })
rex.bind("move/up", "pane.move", { direction = "up" })
rex.bind("move/l", "pane.move", { direction = "right" })
rex.bind("move/right", "pane.move", { direction = "right" })

-- tab mode
rex.bind("tab/h", "client.tab.previous")
rex.bind("tab/left", "client.tab.previous")
rex.bind("tab/up", "client.tab.previous")
rex.bind("tab/k", "client.tab.previous")
rex.bind("tab/l", "client.tab.next")
rex.bind("tab/right", "client.tab.next")
rex.bind("tab/down", "client.tab.next")
rex.bind("tab/j", "client.tab.next")
rex.bind("tab/ctrl+t", "then_normal", { action = "client.tab.new" })
rex.bind("tab/x", "then_normal", { action = "client.tab.close" })
rex.bind("tab/b", "then_normal", { action = "pane.move_to_new_tab" })
for i = 1, 9 do
  rex.bind("tab/" .. tostring(i), "then_normal", { action = "client.tab.goto", args = { index = i } })
end

-- scroll mode
rex.bind("scroll/ctrl+c", "then_normal", { action = "client.scroll.bottom" })
rex.bind("scroll/j", "client.scroll.lines", { count = 1 })
rex.bind("scroll/down", "client.scroll.lines", { count = 1 })
rex.bind("scroll/k", "client.scroll.lines", { count = -1 })
rex.bind("scroll/up", "client.scroll.lines", { count = -1 })
rex.bind("scroll/ctrl+f", "client.scroll.page_down")
rex.bind("scroll/pagedown", "client.scroll.page_down")
rex.bind("scroll/right", "client.scroll.page_down")
rex.bind("scroll/l", "client.scroll.page_down")
rex.bind("scroll/ctrl+b", "client.scroll.page_up")
rex.bind("scroll/pageup", "client.scroll.page_up")
rex.bind("scroll/left", "client.scroll.page_up")
rex.bind("scroll/h", "client.scroll.page_up")
rex.bind("scroll/d", "client.scroll.pages", { count = 0.5 })
rex.bind("scroll/u", "client.scroll.pages", { count = -0.5 })

-- search mode
rex.bind("search/j", "client.scroll.lines", { count = 1 })
rex.bind("search/down", "client.scroll.lines", { count = 1 })
rex.bind("search/k", "client.scroll.lines", { count = -1 })
rex.bind("search/up", "client.scroll.lines", { count = -1 })
rex.bind("search/d", "client.scroll.pages", { count = 0.5 })
rex.bind("search/u", "client.scroll.pages", { count = -0.5 })
rex.bind("search/n", "client.find.next")
rex.bind("search/p", "client.find.previous")

-- ============================================================================
-- Custom Lua block plugin demo (Rex 1.1.0-preview)
-- ============================================================================
rex.plugin{
  name   = "demo",
  module = "demo_block",
}
