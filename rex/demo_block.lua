-- Minimal custom non-terminal block demo for Rex 1.1.0-preview.2
-- Declared in init.lua via: rex.plugin{ name = "demo", module = "demo_block" }
-- Open with: rex block new com.edte.demo.checklist

local style_title   = rex.tui.style{ fg = "cyan", bold = true }
local style_muted   = rex.tui.style{ dim = true }
local style_done    = rex.tui.style{ fg = "green" }
local style_active  = rex.tui.style{ fg = "black", bg = "cyan", bold = true }
local style_counter = rex.tui.style{ fg = "yellow", bold = true }

local DEFAULT_ITEMS = {
  { text = "试一下 j/k 或上下键移动光标", done = true },
  { text = "按 Space / Enter 切换完成状态", done = false },
  { text = "按 r 刷新时间戳并计数", done = false },
  { text = "按 q 关闭当前自定义 block", done = false },
}

local function copy_items(items)
  local out = {}
  for i, item in ipairs(items) do
    out[i] = { text = item.text, done = item.done == true }
  end
  return out
end

local function now_text()
  return os.date("%H:%M:%S")
end

local function ensure_state(self)
  if type(self.state.items) ~= "table" or #self.state.items == 0 then
    self.state.items = copy_items(DEFAULT_ITEMS)
  end
  if type(self.state.cursor) ~= "number" then
    self.state.cursor = 1
  end
  if type(self.state.refreshes) ~= "number" then
    self.state.refreshes = 1
  end
  if type(self.state.updated_at) ~= "string" then
    self.state.updated_at = now_text()
  end
end

local function done_count(items)
  local n = 0
  for _, item in ipairs(items) do
    if item.done then
      n = n + 1
    end
  end
  return n
end

local function update_title(self)
  local items = self.state.items
  local done = done_count(items)
  self:set_title(string.format("Checklist (%d/%d)", done, #items))
end

local function refresh(self)
  self.state.refreshes = (self.state.refreshes or 0) + 1
  self.state.updated_at = now_text()
  self:redraw()
end

rex.block_type{
  name = "com.edte.demo.checklist",
  title = "Checklist Demo",
  description = "最小非终端自定义 block 示例：文本清单 + 按键切换状态与刷新",

  create = function(self)
    ensure_state(self)
    update_title(self)
    rex.log("info", "checklist block created: " .. tostring(self.id))
  end,

  draw = function(self, f)
    ensure_state(self)
    local w = f.width or 40
    local h = f.height or 12
    local items = self.state.items
    local cursor = self.state.cursor
    local done = done_count(items)

    -- Header (1-based coordinates; guarded against very small panes)
    if h >= 2 then
      f:print(2, 2, style_title("Rex Custom Lua Block Demo"))
    end
    if h >= 4 then
      local status = string.format(
        "完成 %d/%d  |  刷新 %d 次  |  上次刷新 %s",
        done, #items, self.state.refreshes, self.state.updated_at
      )
      f:print(2, 3, style_muted(rex.text.truncate(status, math.max(1, w - 4))))
    end

    -- Checklist rows
    local start_y = 5
    local max_rows = math.max(0, h - start_y - 3)
    for i = 1, math.min(#items, max_rows) do
      local item = items[i]
      local marker = item.done and "[x]" or "[ ]"
      local line = string.format(" %s %s ", marker, item.text)
      local clipped = rex.text.truncate(line, math.max(1, w - 4))
      local y = start_y + i - 1

      if i == cursor then
        f:print(2, y, style_active(rex.text.pad(clipped, math.max(1, w - 4))))
      elseif item.done then
        f:print(2, y, style_done(clipped))
      else
        f:print(2, y, clipped)
      end
    end

    -- Footer counter & key hints
    local footer_y = start_y + #items + 1
    if h >= footer_y then
      local badge = done == #items
        and style_done("全部完成！")
        or style_counter(string.format("当前第 %d 项", cursor))
      f:print(2, footer_y, badge)
    end
    if h >= footer_y + 2 then
      f:print(
        2,
        footer_y + 2,
        style_muted(rex.text.truncate("j/k 移动  ·  space/enter 切换  ·  r 刷新  ·  a 重置  ·  q 关闭", math.max(1, w - 4)))
      )
    end
  end,

  key = function(self, ev)
    ensure_state(self)
    local k = ev and ev.key or ""
    local items = self.state.items
    local count = #items

    if k == "j" or k == "down" then
      self.state.cursor = math.min(count, self.state.cursor + 1)
      self:redraw()
    elseif k == "k" or k == "up" then
      self.state.cursor = math.max(1, self.state.cursor - 1)
      self:redraw()
    elseif k == "space" or k == "enter" or k == " " then
      -- Assign a fresh copy to the top-level state key so Rex persists it
      local next_items = copy_items(items)
      local idx = self.state.cursor
      if next_items[idx] then
        next_items[idx].done = not next_items[idx].done
        self.state.items = next_items
        update_title(self)
        self:redraw()
      end
    elseif k == "r" then
      refresh(self)
    elseif k == "a" then
      self.state.items = copy_items(DEFAULT_ITEMS)
      self.state.cursor = 1
      self.state.updated_at = now_text()
      update_title(self)
      self:redraw()
    elseif k == "q" then
      self:close()
    end
  end,
}
