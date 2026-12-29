-- temp_english.lua
-- 中文态下的轻量临时英文支持：
--   1) ' 引导任意长度临时英文/符号（如 'kitty / 'ctrl+l），空格或回车去前导 ' 直接上屏并保持中文态；
--      单按 ' 仍可出配对中文单引号 ‘ / ’（空格选首选，; 选次选，回车出半角 '）。
--   2) /字母 引导斜杠命令（如 /compact / /grill-me），空格或回车保留 / 直接上屏并保持中文态；
--      单按 / 仍走原 punctuator 出顿号 、。

local kAccepted = 1
local kNoop = 2

local KEY_RETURN = 0xff0d
local KEY_KP_ENTER = 0xff8d

local quote_open = true

local translator = {}

function translator.func(input, seg, env)
    if seg:has_tag("temp_en") then
        if input == "'" then
            local first_q = quote_open and "‘" or "’"
            local second_q = quote_open and "’" or "‘"
            yield(Candidate("temp_en", seg.start, seg._end, first_q, "临时英文"))
            yield(Candidate("temp_en", seg.start, seg._end, second_q, ""))
            yield(Candidate("temp_en", seg.start, seg._end, "'", ""))
            return
        end
        if #input >= 2 and input:sub(1, 1) == "'" then
            local cand = Candidate("temp_en", seg.start, seg._end, input:sub(2), "")
            cand.quality = 1000000
            yield(cand)
            return
        end
    end

    if seg:has_tag("slash_cmd") then
        if #input >= 2 and input:sub(1, 1) == "/" then
            local cand = Candidate("slash_cmd", seg.start, seg._end, input, "")
            cand.quality = 1000000
            yield(cand)
            return
        end
    end
end

local processor = {}

function processor.init(env)
    local ctx = env.engine.context
    env.commit_conn = ctx.commit_notifier:connect(function(c)
        local text = c:get_commit_text() or ""
        if text == "‘" then
            quote_open = false
        elseif text == "’" then
            quote_open = true
        end
    end)
end

function processor.fini(env)
    if env.commit_conn then
        env.commit_conn:disconnect()
    end
end

function processor.func(key, env)
    if key:release() or key:ctrl() or key:alt() or key:super() or key:shift() then
        return kNoop
    end

    local code = key.keycode
    if code ~= KEY_RETURN and code ~= KEY_KP_ENTER then
        return kNoop
    end

    local context = env.engine.context
    if context:get_option("ascii_mode") or not context:is_composing() then
        return kNoop
    end

    local inp = context.input or ""
    if #inp < 2 then
        return kNoop
    end

    local seg = context.composition:back()
    if seg and (seg:has_tag("temp_en") or seg:has_tag("slash_cmd")) then
        if context:confirm_current_selection() then
            if context:is_composing() then
                context:commit()
            end
            return kAccepted
        end
    end

    return kNoop
end

return {
    processor = processor,
    translator = translator,
}
