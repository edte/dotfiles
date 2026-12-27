local SEND_OPT_BS = (os.getenv("HOME") or "") .. "/Library/Rime/tools/send_opt_bs"

local kAccepted = 1
local kNoop = 2

local KEY_SPACE = 0x20
local KEY_ESCAPE = 0xff1b
local KEY_W = 0x77
local KEY_F18 = 0xffcf
local KEY_F19 = 0xffd0
local AUTO_SPACE_DEBOUNCE_MS = 300

local MODIFIER_KEYS = {
    [0xffe1] = true, [0xffe2] = true,
    [0xffe3] = true, [0xffe4] = true,
    [0xffe5] = true,
    [0xffe7] = true, [0xffe8] = true,
    [0xffe9] = true, [0xffea] = true,
    [0xffeb] = true, [0xffec] = true,
    [0xffed] = true, [0xffee] = true,
}

local function get_time_ms()
    if rime_api and rime_api.get_time_ms then
        return rime_api.get_time_ms()
    end
    return os.time() * 1000
end

local function is_alpha_lower(code)
    return code >= 0x61 and code <= 0x7a
end

local M = {}

function M.init(env)
    env.last_code = ""
    env.last_trigger = nil
    env.auto_commit_ms = 0

    local ctx = env.engine.context
    env.update_conn = ctx.update_notifier:connect(function(c)
        if c:is_composing() then
            local inp = c.input or ""
            if #inp > 0 then
                env.last_code = inp
            end
        end
    end)

    env.commit_conn = ctx.commit_notifier:connect(function(c)
        local code = env.last_code or ""
        if env.last_trigger == "alpha" and #code >= 4 and code:find("%a") then
            env.auto_commit_ms = get_time_ms()
        else
            env.auto_commit_ms = 0
        end
        env.last_code = ""
        env.last_trigger = nil
    end)
end

function M.fini(env)
    if env.update_conn then
        env.update_conn:disconnect()
    end
    if env.commit_conn then
        env.commit_conn:disconnect()
    end
end

function M.func(key, env)
    if key:release() then
        return kNoop
    end

    local context = env.engine.context
    local code = key.keycode
    local no_mods = not key:ctrl() and not key:alt() and not key:super() and not key:shift()

    -- Swallow accidental Space right after a 4-code auto-commit in Chinese non-composing state.
    if code == KEY_SPACE and no_mods then
        if not context:get_option("ascii_mode") and not context:is_composing() and env.auto_commit_ms > 0 then
            local dt = get_time_ms() - env.auto_commit_ms
            env.auto_commit_ms = 0
            if dt >= 0 and dt <= AUTO_SPACE_DEBOUNCE_MS then
                return kAccepted
            end
        else
            env.auto_commit_ms = 0
        end
        env.last_trigger = "other"
        return kNoop
    end

    -- Any non-modifier keypress ends the post-auto-commit space debounce window.
    if not MODIFIER_KEYS[code] then
        env.auto_commit_ms = 0
        if no_mods and is_alpha_lower(code) then
            env.last_trigger = "alpha"
        else
            env.last_trigger = "other"
        end
    end

    -- Esc keycode = 65307 (only switch to ASCII in vim_mode apps such as terminals)
    if code == KEY_ESCAPE then
        if context:get_option("vim_mode") and not context:get_option("ascii_mode") then
            context:set_option("ascii_mode", true)
        end
        return kNoop
    end

    -- F18 (0xffcf, from Karabiner Left Command tap): force English (idempotent)
    if code == KEY_F18 and no_mods then
        if context:is_composing() then
            context:clear()
        end
        if not context:get_option("ascii_mode") then
            context:set_option("ascii_mode", true)
        end
        return kAccepted
    end

    -- F19 (0xffd0, from Karabiner Right Command tap): force Chinese (idempotent)
    if code == KEY_F19 and no_mods then
        if context:get_option("ascii_mode") then
            context:set_option("ascii_mode", false)
        end
        return kAccepted
    end

    -- Ctrl+Space: clear composing box before toggling ascii_mode
    if code == KEY_SPACE and key:ctrl() and not key:alt() and not key:super() and not key:shift() then
        if context:is_composing() then
            context:clear()
        end
        context:set_option("ascii_mode", not context:get_option("ascii_mode"))
        return kAccepted
    end

    -- Ctrl+W:
    --   composing -> clear box first
    --   terminal (vim_mode=true) -> passthrough Ctrl+W natively
    --   GUI app (Chinese or English) -> send Option+BackSpace (native macOS word delete)
    if code == KEY_W and key:ctrl() and not key:alt() and not key:super() and not key:shift() then
        if context:is_composing() then
            context:clear()
        end
        if context:get_option("vim_mode") then
            return kNoop
        end
        os.execute(SEND_OPT_BS .. " &")
        return kAccepted
    end

    return kNoop
end

return M
