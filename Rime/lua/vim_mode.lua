local TMUX_ROOT_ACTION = (os.getenv("HOME") or "") .. "/dotfiles/tmux/scripts/rime_tmux_action.sh"
local SYNC_RIME_CTX = (os.getenv("HOME") or "") .. "/dotfiles/tmux/scripts/sync_rime_ctx.sh"
local TERM_CTX_PREFIX = "/tmp/rime_term_ctx_"

local TERM_APP_OPTIONS = {
    { opt = "term_app_kitty", name = "kitty" },
}

local kAccepted = 1
local kNoop = 2

local KEY_SPACE = 0x20
local KEY_BACKSPACE = 0xff08
local KEY_ESCAPE = 0xff1b
local KEY_RETURN = 0xff0d
local KEY_KP_ENTER = 0xff8d
local KEY_C = 0x63
local KEY_D = 0x64
local KEY_W = 0x77
local KEY_F18 = 0xffcf
local KEY_F19 = 0xffd0
local AUTO_SPACE_DEBOUNCE_MS = 300
local TRANSIENT_HANDOFF_MS = 250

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

local function is_popup_ctx(ctx_str)
    return ctx_str ~= nil and ctx_str:sub(-6) == ":popup"
end

local function sync_term_ctx(env, context, apply_mode, force)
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
    if env.transient_from_ctx then
        if ctx_str ~= env.transient_from_ctx or get_time_ms() > (env.transient_until_ms or 0) then
            env.transient_from_ctx = nil
            env.transient_until_ms = 0
        elseif not force then
            -- Tmux is still asynchronously writing :copy / :popup; ignore stale pre-transition :agent ctx.
            return
        end
    end
    if not force and ctx_str == env.last_term_ctx then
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
    env.transient_from_ctx = nil
    env.transient_until_ms = 0
    env.ime_wedge_guard = false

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
        if name == "term_app_kitty" and get_term_app(c) then
            env.transient_from_ctx = nil
            env.transient_until_ms = 0
            sync_term_ctx(env, c, true, true)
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
    local is_ctrl_only = key:ctrl() and not key:alt() and not key:super() and not key:shift()
    local term_app = get_term_app(context)
    local is_terminal = (context:get_option("vim_mode") and true or false) or (term_app ~= nil)

    -- F18 (0xffcf, from Karabiner Left Command tap): force English (idempotent)
    if code == KEY_F18 and no_mods then
        env.auto_commit_ms = 0
        env.last_trigger = "other"
        env.ime_wedge_guard = false
        env.transient_from_ctx = nil
        env.transient_until_ms = 0
        if term_app then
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
        env.ime_wedge_guard = false
        env.transient_from_ctx = nil
        env.transient_until_ms = 0
        if term_app then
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
        env.ime_wedge_guard = false
        env.transient_from_ctx = nil
        env.transient_until_ms = 0
        if term_app then
            local ctx_str = read_term_ctx(term_app)
            if not is_agent_ctx(ctx_str) then
                if ctx_str then
                    env.last_term_ctx = ctx_str
                    env.term_ctx_inited = true
                end
                if not context:get_option("ascii_mode") then
                    context:set_option("ascii_mode", true)
                end
            end
        elseif is_terminal then
            if not context:get_option("ascii_mode") then
                context:set_option("ascii_mode", true)
            end
        end
        return kNoop
    end

    -- Terminal tmux root shortcuts (Ctrl+G/H/L/Y):
    --   - composing: clear box and dispatch directly via tmux socket (Squirrel consumes the key),
    --     and arm ime_wedge_guard in case kitty's macOS IME state machine drops subsequent Ctrl+H/L/G/Y.
    --   - non-composing (normal): return kNoop so tmux bind-key -n runs natively (never double-fires).
    --   - non-composing (guarded): pass to kitty AND schedule a 40ms fallback that only fires if tmux
    --     did not consume the key (detected via /tmp/rime_tmux_pending_<action>).
    if is_ctrl_only and term_app then
        local ctrl_char = TMUX_PASSTHROUGH_CTRL_KEYS[code]
        if ctrl_char then
            local cur_ctx = read_term_ctx(term_app)
            if is_popup_ctx(cur_ctx) then
                return kNoop
            end
            env.auto_commit_ms = 0
            env.last_trigger = "other"
            -- Ctrl+Y (copy-mode) / Ctrl+L (window switcher popup): mark transient ctx and force ASCII immediately.
            -- Hold a short handoff guard while tmux asynchronously writes :copy/:popup so rapid next keys do not flip back to ZH.
            if ctrl_char == "y" or ctrl_char == "l" then
                env.last_term_ctx = (ctrl_char == "y") and ":copy" or ":popup"
                env.term_ctx_inited = true
                if is_agent_ctx(cur_ctx) then
                    env.transient_from_ctx = cur_ctx
                    env.transient_until_ms = get_time_ms() + TRANSIENT_HANDOFF_MS
                else
                    env.transient_from_ctx = nil
                    env.transient_until_ms = 0
                end
                if not context:get_option("ascii_mode") then
                    context:set_option("ascii_mode", true)
                end
            else
                -- Ctrl+H (last window) / Ctrl+G (companion shell): invalidate cached ctx so round-trip switches
                -- or switches after manual overrides always re-sync to the target pane's mode.
                env.last_term_ctx = nil
                env.transient_from_ctx = nil
                env.transient_until_ms = 0
            end
            if context:is_composing() then
                context:clear()
                env.ime_wedge_guard = true
                os.execute(TMUX_ROOT_ACTION .. " " .. term_app .. " " .. ctrl_char .. " >>/tmp/rime_tmux_action.log 2>&1 &")
                return kAccepted
            end
            if env.ime_wedge_guard then
                local token = tostring(get_time_ms()) .. "_" .. tostring(code)
                local pf = io.open("/tmp/rime_tmux_pending_" .. ctrl_char, "w")
                if pf then
                    pf:write(token)
                    pf:close()
                end
                os.execute(TMUX_ROOT_ACTION .. " " .. term_app .. " " .. ctrl_char .. " --fallback " .. token .. " >>/tmp/rime_tmux_action.log 2>&1 &")
            end
            return kNoop
        end
    end

    -- Any non-modifier keypress (other than the guarded Ctrl+G/H/L/Y above) clears kitty's IME state.
    if not MODIFIER_KEYS[code] then
        env.ime_wedge_guard = false
    end

    local is_ctrl_exit = is_ctrl_only and (code == KEY_C or code == KEY_D)
    local exit_target_agent = term_app and is_ctrl_exit and is_agent_ctx(read_term_ctx(term_app))

    -- Sync terminal agent/shell/copy context before handling the first key in a new pane.
    -- Skip switching EN -> ZH on Ctrl+C/Ctrl+D when targeting an agent pane (e.g. exiting agy right after Ctrl+L/Y).
    if term_app and not MODIFIER_KEYS[code] and not exit_target_agent then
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

    -- Probe in-pane command transitions (shell <-> agy/codex) even for long-lived shells without new zsh hooks.
    if term_app then
        local is_submit_enter = no_mods and (code == KEY_RETURN or code == KEY_KP_ENTER) and not context:is_composing()
        local is_agent_exit = is_ctrl_exit and (exit_target_agent or is_agent_ctx(env.last_term_ctx))
        if is_submit_enter or is_agent_exit then
            os.execute(SYNC_RIME_CTX .. " --probe " .. term_app .. " >/dev/null 2>&1 &")
        end
    end

    -- Word delete (Ctrl+W in terminal, or Option+BackSpace from Karabiner Ctrl+W in GUI):
    --   composing -> clear box only (do not delete committed text behind it)
    --   non-composing -> passthrough natively
    local is_alt_bs = (code == KEY_BACKSPACE) and key:alt() and not key:ctrl() and not key:super() and not key:shift()
    if (code == KEY_W and is_ctrl_only) or is_alt_bs then
        if context:is_composing() then
            context:clear()
            return is_alt_bs and kAccepted or kNoop
        end
        return kNoop
    end

    return kNoop
end

return M
