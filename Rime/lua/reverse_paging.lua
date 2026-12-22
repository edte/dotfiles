-- 仅在反查模式（输入含 `）且有候选菜单时，允许 , / . 翻页。
-- 平时正常打字时透传 , / .，直接上屏并输出标点。

local kAccepted = 1
local kNoop = 2

local KEY_COMMA = 0x2C
local KEY_PERIOD = 0x2E

local function reverse_paging(key, env)
    if key:release() or key:ctrl() or key:alt() or key:super() or key:shift() then
        return kNoop
    end

    local keycode = key.keycode
    if keycode ~= KEY_COMMA and keycode ~= KEY_PERIOD then
        return kNoop
    end

    local context = env.engine.context
    if not context:has_menu() or not context.input:find("`", 1, true) then
        return kNoop
    end

    local segment = context.composition:back()
    local menu = segment and segment.menu
    if not menu then
        return kNoop
    end

    local page_size = env.engine.schema.page_size
    local cur_page = math.floor(segment.selected_index / page_size)

    if keycode == KEY_COMMA then
        if cur_page > 0 then
            segment.selected_index = (cur_page - 1) * page_size
            return kAccepted
        end
        return kNoop
    end

    -- KEY_PERIOD: 尝试翻到下一页；若已在最后一页则吞掉避免误打句号
    local next_page_start = (cur_page + 1) * page_size
    if menu:prepare(next_page_start + 1) > next_page_start then
        segment.selected_index = next_page_start
    end
    return kAccepted
end

return reverse_paging
