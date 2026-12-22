local SEND_OPT_BS = (os.getenv("HOME") or "") .. "/Library/Rime/tools/send_opt_bs"

local function vim_mode(key, env)
    if key:release() then
        return 2
    end

    local context = env.engine.context

    -- Esc keycode = 65307
    if key.keycode == 65307 then
        local is_ascii = context:get_option("ascii_mode")
        if not is_ascii then
            context:set_option("ascii_mode", true)
        end
        return 2
    end

    -- Ctrl+W: composing -> clear box; Chinese idle -> Option+BackSpace; ASCII/terminal -> passthrough
    if key.keycode == 0x77 and key:ctrl() and not key:alt() and not key:super() and not key:shift() then
        if context:is_composing() then
            context:clear()
            return 1
        end
        if not context:get_option("ascii_mode") then
            os.execute(SEND_OPT_BS .. " &")
            return 1
        end
        return 2
    end

    return 2
end

return vim_mode
