local SEND_OPT_BS = (os.getenv("HOME") or "") .. "/Library/Rime/tools/send_opt_bs"

local function vim_mode(key, env)
    if key:release() then
        return 2
    end

    local context = env.engine.context

    -- Esc keycode = 65307 (only switch to ASCII in vim_mode apps such as terminals)
    if key.keycode == 65307 then
        if context:get_option("vim_mode") and not context:get_option("ascii_mode") then
            context:set_option("ascii_mode", true)
        end
        return 2
    end

    local no_mods = not key:ctrl() and not key:alt() and not key:super() and not key:shift()

    -- F18 (0xffcf, from Karabiner Left Command tap): force English (idempotent)
    if key.keycode == 0xffcf and no_mods then
        if context:is_composing() then
            context:clear()
        end
        if not context:get_option("ascii_mode") then
            context:set_option("ascii_mode", true)
        end
        return 1
    end

    -- F19 (0xffd0, from Karabiner Right Command tap): force Chinese (idempotent)
    if key.keycode == 0xffd0 and no_mods then
        if context:get_option("ascii_mode") then
            context:set_option("ascii_mode", false)
        end
        return 1
    end

    -- Ctrl+Space: clear composing box before toggling ascii_mode
    if key.keycode == 0x20 and key:ctrl() and not key:alt() and not key:super() and not key:shift() then
        if context:is_composing() then
            context:clear()
        end
        context:set_option("ascii_mode", not context:get_option("ascii_mode"))
        return 1
    end

    -- Ctrl+W:
    --   composing -> clear box first
    --   terminal (vim_mode=true) -> passthrough Ctrl+W natively
    --   GUI app (Chinese or English) -> send Option+BackSpace (native macOS word delete)
    if key.keycode == 0x77 and key:ctrl() and not key:alt() and not key:super() and not key:shift() then
        if context:is_composing() then
            context:clear()
        end
        if context:get_option("vim_mode") then
            return 2
        end
        os.execute(SEND_OPT_BS .. " &")
        return 1
    end

    return 2
end

return vim_mode
