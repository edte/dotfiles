local SEND_OPT_BS = (os.getenv("HOME") or "") .. "/Library/Rime/tools/send_opt_bs"
local TMUX_ROOT_ACTION = (os.getenv("HOME") or "") .. "/dotfiles/tmux/scripts/rime_tmux_action.sh"
local TERM_CTX_PREFIX = "/tmp/rime_term_ctx_"

local TERM_APP_OPTIONS = {
    { opt = "term_app_kitty", name = "kitty" },
    { opt = "term_app_cmux", name = "cmux" },
    { opt = "term_app_weterm", name = "weterm" },
}

local kAccepted = 1
local kNoop = 2

local KEY_SPACE = 0x20
local KEY_ESCAPE = 0xff1b
local KEY_W = 0x77
local KEY_F18 = 0xffcf
local KEY_F19 = 0xffd0
local AUTO_SPACE_DEBOUNCE_MS = 300

-- Terminal tmux root-table shortcuts (Ctrl+G/H/L/Y):
-- When composing, Squirrel consumes the key event that clears marked text, so invoke tmux directly.
local TMUX_PASSTHROUGH_CTRL_KEYS = {
    [0x67] = "g", -- Ctrl+G (toggle companion shell)
    [0x68] = "h", -- Ctrl+H (last window)
    [0x6c] = "l", -- Ctrl+L (switch window)
    [0x79] = "y", -- Ctrl+Y (copy-mode)
}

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

local function get_term_app(context)
    for _, item in ipairs(TERM_APP_OPTIONS) do
        if context:get_option(item.opt) then
            return item.name
        end
    end
    return nil
end

local function read_term_ctx(app)
    if not app then
        return nil
    end
    local f = io.open(TERM_CTX_PREFIX .. app, "r")
    if not f then
        return nil
    end
    local s = f:read("*l")
    f:close()
    if not s or #s == 0 then
        return nil
    end
    return s
end

local function is_agent_ctx(ctx_str)
    return ctx_str ~= nil and ctx_str:sub(-6) == ":agent"
end

local function sync_term_ctx(env, context, apply_mode)
    local app = get_term_app(context)
    if not app then
        return
    end
    local ctx_str = read_term_ctx(app)
    if not ctx_str then
        if apply_mode and not env.term_ctx_inited then
            env.term_ctx_inited = true
            if not context:get_option("ascii_mode") then
                context:set_option("ascii_mode", true)
            end
        end
        return
    end
    if ctx_str == env.last_term_ctx then
        return
    end
    env.last_term_ctx = ctx_str
    env.term_ctx_inited = true
    if not apply_mode then
        return
    end
    local target_ascii = not is_agent_ctx(ctx_str)
    if target_ascii and context:is_composing() then
        context:clear()
    end
    local cur_ascii = context:get_option("ascii_mode") and true or false
    if cur_ascii ~= target_ascii then
        context:set_option("ascii_mode", target_ascii)
    end
end

local M = {}

function M.init(env)
    env.last_code = ""
    env.last_trigger = nil
    env.auto_commit_ms = 0
    env.last_term_ctx = nil
    env.term_ctx_inited = false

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

    env.option_conn = ctx.option_update_notifier:connect(function(c, name)
        if name == "vim_mode" or name == "term_app_kitty" or name == "term_app_cmux" or name == "term_app_weterm" then
            if c:get_option("vim_mode") and get_term_app(c) then
                sync_term_ctx(env, c, true)
            end
        end
    end)
end

function M.fini(env)
    if env.update_conn then
        env.update_conn:disconnect()
    end
    if env.commit_conn then
        env.commit_conn:disconnect()
    end
    if env.option_conn then
        env.option_conn:disconnect()
    end
end

function M.func(key, env)
    if key:release() then
        return kNoop
    end

    local context = env.engine.context
    local code = key.keycode
    local no_mods = not key:ctrl() and not key:alt() and not key:super() and not key:shift()
    local is_vim_mode = context:get_option("vim_mode") and true or false

    -- F18 (0xffcf, from Karabiner Left Command tap): force English (idempotent)
    if code == KEY_F18 and no_mods then
        env.auto_commit_ms = 0
        env.last_trigger = "other"
        if is_vim_mode then
            sync_term_ctx(env, context, false)
        end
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
        env.auto_commit_ms = 0
        env.last_trigger = "other"
        if is_vim_mode then
            sync_term_ctx(env, context, false)
        end
        if context:get_option("ascii_mode") then
            context:set_option("ascii_mode", false)
        end
        return kAccepted
    end

    -- Esc keycode = 65307 (switch to ASCII in non-agent terminal panes such as vim/shell)
    if code == KEY_ESCAPE then
        env.auto_commit_ms = 0
        env.last_trigger = "other"
        if is_vim_mode then
            sync_term_ctx(env, context, false)
            if not is_agent_ctx(env.last_term_ctx) and not context:get_option("ascii_mode") then
                context:set_option("ascii_mode", true)
            end
        end
        return kNoop
    end

    -- Sync terminal agent/shell/copy context before handling the first key in a new pane.
    if is_vim_mode and not MODIFIER_KEYS[code] then
        sync_term_ctx(env, context, true)
    end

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

    -- Ctrl+W / tmux root shortcuts (Ctrl+G/H/L/Y):
    local is_ctrl_only = key:ctrl() and not key:alt() and not key:super() and not key:shift()
    if is_ctrl_only and is_vim_mode then
        local term_app = get_term_app(context)
        local ctrl_char = term_app and TMUX_PASSTHROUGH_CTRL_KEYS[code]
        if ctrl_char then
            -- Ctrl+Y enters tmux copy-mode: switch to ASCII immediately so fast j/k scrolling never types Chinese.
            if ctrl_char == "y" and not context:get_option("ascii_mode") then
                context:set_option("ascii_mode", true)
            end
            if context:is_composing() then
                context:clear()
                os.execute(TMUX_ROOT_ACTION .. " " .. term_app .. " " .. ctrl_char .. " >/dev/null 2>&1 &")
                return kAccepted
            end
            return kNoop
        end
    end

    -- Ctrl+W:
    --   composing -> clear box first
    --   terminal (vim_mode=true) -> passthrough Ctrl+W natively
    --   GUI app (Chinese or English) -> send Option+BackSpace (native macOS word delete)
    if code == KEY_W and is_ctrl_only then
        if context:is_composing() then
            context:clear()
        end
        if is_vim_mode then
            return kNoop
        end
        os.execute(SEND_OPT_BS .. " &")
        return kAccepted
    end

    return kNoop
end

return M
