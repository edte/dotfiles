-- Rime typing & switching telemetry for moran_fixed (read-only sidecar).
--
-- Privacy design:
--   - Chinese composing/commits record code & committed text for shortcut/mistake tuning.
--   - ASCII (English) mode NEVER records typed plaintext; only counts & switch/backspace events.
--   - Logs are written to the private repo: ~/code/input-analyze/data/<host>/YYYY-MM-DD.jsonl
--
-- Always returns kNoop (2) so normal input handling is never altered.

local kNoop = 2

-- Windows guard: typing_stats relies on macOS scutil/ioreg and ~/code/input-analyze.
-- Return a safe no-op processor on Windows so Weasel never spawns console popups.
if package.config:sub(1, 1) == "\\" then
    return {
        init = function() end,
        fini = function() end,
        func = function() return kNoop end,
    }
end

local KEY_BACKSPACE = 0xff08
local KEY_TAB = 0xff09
local KEY_ISO_LEFT_TAB = 0xfe20
local KEY_RETURN = 0xff0d
local KEY_KP_ENTER = 0xff8d
local KEY_ESCAPE = 0xff1b
local KEY_SPACE = 0x20
local KEY_SEMICOLON = 0x3b
local KEY_SHIFT_L = 0xffe1
local KEY_SHIFT_R = 0xffe2
local KEY_CAPS_LOCK = 0xffe5
local KEY_EISU_TOGGLE = 0xff30
local KEY_F18 = 0xffcf
local KEY_F19 = 0xffd0
local KEY_W = 0x77
local KEY_MINUS = 0x2d
local KEY_EQUAL = 0x3d
local KEY_COMMA = 0x2c
local KEY_PERIOD = 0x2e
local KEY_DELETE = 0xffff
local KEY_HOME = 0xff50
local KEY_LEFT = 0xff51
local KEY_UP = 0xff52
local KEY_RIGHT = 0xff53
local KEY_DOWN = 0xff54
local KEY_PAGE_UP = 0xff55
local KEY_PAGE_DOWN = 0xff56
local KEY_END = 0xff57
local KEY_BRACKET_LEFT = 0x5b
local KEY_BRACKET_RIGHT = 0x5d

local TRACKED_FUNC_KEYS = {
    [KEY_RETURN] = "enter",
    [KEY_KP_ENTER] = "enter",
    [KEY_TAB] = "tab",
    [KEY_ISO_LEFT_TAB] = "shift+tab",
    [KEY_ESCAPE] = "esc",
    [KEY_DELETE] = "del",
    [KEY_HOME] = "home",
    [KEY_LEFT] = "left",
    [KEY_UP] = "up",
    [KEY_RIGHT] = "right",
    [KEY_DOWN] = "down",
    [KEY_PAGE_UP] = "pgup",
    [KEY_PAGE_DOWN] = "pgdn",
    [KEY_END] = "end",
}

local MODIFIER_KEYS = {
    [0xffe1] = true, [0xffe2] = true, -- Shift L/R
    [0xffe3] = true, [0xffe4] = true, -- Control L/R
    [0xffe5] = true,                  -- Caps Lock
    [0xffe7] = true, [0xffe8] = true, -- Meta L/R
    [0xffe9] = true, [0xffea] = true, -- Alt L/R
    [0xffeb] = true, [0xffec] = true, -- Super L/R
    [0xffed] = true, [0xffee] = true, -- Hyper L/R
}

local SPECIAL_KEY_NAMES = {
    [0x20] = "space",
    [0xff08] = "bs",
    [0xff09] = "tab",
    [0xff0d] = "enter",
    [0xff8d] = "kp_enter",
    [0xff1b] = "esc",
    [0xffff] = "del",
    [0xff50] = "home",
    [0xff51] = "left",
    [0xff52] = "up",
    [0xff53] = "right",
    [0xff54] = "down",
    [0xff55] = "pgup",
    [0xff56] = "pgdn",
    [0xff57] = "end",
}

local function format_hotkey(key)
    local code = key.keycode
    if MODIFIER_KEYS[code] then
        return nil
    end
    local mods = {}
    if key:ctrl() then mods[#mods + 1] = "ctrl" end
    if key:alt() then mods[#mods + 1] = "alt" end
    if key:super() then mods[#mods + 1] = "super" end
    if #mods == 0 then
        return nil
    end
    if key:shift() then mods[#mods + 1] = "shift" end

    local name = SPECIAL_KEY_NAMES[code]
    if not name then
        if code >= 0x21 and code <= 0x7e then
            name = string.char(code):lower()
        elseif code >= 0xffbe and code <= 0xffc9 then
            name = "f" .. tostring(code - 0xffbd)
        else
            name = string.format("0x%x", code)
        end
    end
    mods[#mods + 1] = name
    return table.concat(mods, "+")
end

local FLUSH_BATCH_SIZE = 30
local FLUSH_INTERVAL_MS = 5000
local KEYS_FLUSH_INTERVAL_MS = 60000
local SWITCH_REASON_TTL_MS = 1500
local REGRET_WINDOW_MS = 5000
local INIT_SYNC_WINDOW_MS = 100
local AUTO_SPACE_DEBOUNCE_MS = 300
local AUTO_SPACE_OBSERVE_MS = 1000

-- Process-wide shared buffer so multi-app sessions flush in strict chronological order.
local shared_buf = {}
local shared_last_flush_ms = 0
local shared_keys_zh = {}
local shared_keys_en = {}
local shared_keys_last_flush_ms = 0
local dir_ready = false
local next_sid = 0
local cached_host = nil

local function read_cmd_line(cmd)
    local p = io.popen(cmd)
    if not p then
        return nil
    end
    local out = p:read("*a")
    p:close()
    if not out or #out == 0 then
        return nil
    end
    return out
end

local function get_host_id()
    if cached_host then
        return cached_host
    end
    local name = read_cmd_line("scutil --get LocalHostName 2>/dev/null")
        or read_cmd_line("hostname -s 2>/dev/null")
        or "unknown"
    name = name:match("^%s*(.-)%s*$") or "unknown"
    name = name:lower():gsub("[^%w%-_]+", "-"):gsub("^-+", ""):gsub("-+$", "")
    if #name == 0 then
        name = "unknown"
    end

    -- Append a short hardware UUID suffix so two Macs with the same hostname never collide.
    local ioreg = read_cmd_line("/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null")
    local uuid = ioreg and ioreg:match('"IOPlatformUUID"%s*=%s*"([%x%-]+)"')
    if uuid then
        local short = uuid:gsub("%-", ""):sub(1, 8):lower()
        if #short > 0 then
            name = name .. "-" .. short
        end
    end

    cached_host = name
    return cached_host
end

local function get_time_ms()
    if rime_api and rime_api.get_time_ms then
        return rime_api.get_time_ms()
    end
    return os.time() * 1000
end

local function json_escape(s)
    if s == nil then
        return ""
    end
    s = tostring(s)
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\n", "\\n")
    s = s:gsub("\r", "\\r")
    s = s:gsub("\t", "\\t")
    s = s:gsub("[%z\1-\31]", function(c)
        return string.format("\\u%04x", string.byte(c))
    end)
    return s
end

local encode_json

local function json_val(v)
    local tv = type(v)
    if tv == "string" then
        return '"' .. json_escape(v) .. '"'
    elseif tv == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        return tostring(math.floor(v) == v and math.floor(v) or v)
    elseif tv == "boolean" then
        return v and "true" or "false"
    elseif tv == "table" then
        return encode_json(v)
    end
    return "null"
end

encode_json = function(obj)
    local parts = {}
    for k, v in pairs(obj) do
        if v ~= nil then
            parts[#parts + 1] = '"' .. json_escape(k) .. '":' .. json_val(v)
        end
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ",") .. "}"
end

local function flush_keys_bucket(env, force)
    local now = get_time_ms()
    if shared_keys_last_flush_ms == 0 then
        shared_keys_last_flush_ms = now
    end
    if not force and (now - shared_keys_last_flush_ms) < KEYS_FLUSH_INTERVAL_MS then
        return
    end
    local has_zh = next(shared_keys_zh) ~= nil
    local has_en = next(shared_keys_en) ~= nil
    if not has_zh and not has_en then
        shared_keys_last_flush_ms = now
        return
    end
    local ev = {
        e = "keys",
        t = now,
    }
    if has_zh then ev.zh = shared_keys_zh end
    if has_en then ev.en = shared_keys_en end
    shared_buf[#shared_buf + 1] = encode_json(ev)
    shared_keys_zh = {}
    shared_keys_en = {}
    shared_keys_last_flush_ms = now
end

local function bump_func_key(is_ascii, name)
    local bucket = is_ascii and shared_keys_en or shared_keys_zh
    bucket[name] = (bucket[name] or 0) + 1
end

local function flush_buffer(env, force)
    flush_keys_bucket(env, force)
    local now = get_time_ms()
    local n = #shared_buf
    if n == 0 then
        return
    end
    if not force and n < FLUSH_BATCH_SIZE and (now - shared_last_flush_ms) < FLUSH_INTERVAL_MS then
        return
    end
    local path = env.log_dir .. "/" .. os.date("%Y-%m-%d") .. ".jsonl"
    local f = io.open(path, "a")
    if f then
        f:write(table.concat(shared_buf, "\n"), "\n")
        f:close()
    end
    shared_buf = {}
    shared_last_flush_ms = now
end

local function push_event(env, obj, force)
    if env.sid then
        obj.sid = env.sid
    end
    shared_buf[#shared_buf + 1] = encode_json(obj)
    flush_buffer(env, force)
end

local function reset_compose(env)
    env.composing = false
    env.compose_start_ms = nil
    env.compose_bs = 0
    env.last_code = ""
    env.peak_code = ""
    env.last_sel_idx = 0
    env.last_page = 0
    env.page_turns = 0
    env.last_select_key = nil
    env.last_semicolon_ms = 0
end

local function is_plain_ascii_key(key)
    local code = key.keycode
    if code < 0x21 or code > 0x7e then
        return false
    end
    return not key:ctrl() and not key:alt() and not key:super()
end

local function is_alpha_lower(code)
    return code >= 0x61 and code <= 0x7a
end

local function is_digit_1_to_9(code)
    return code >= 0x31 and code <= 0x39
end

local function set_pending_switch(env, reason, cleared)
    env.pending_switch_reason = reason
    env.pending_switch_ts = get_time_ms()
    env.pending_switch_cleared = cleared and true or false
end

local function consume_switch_reason(env, now)
    local reason = env.pending_switch_reason
    local ts = env.pending_switch_ts
    local cleared = env.pending_switch_cleared
    env.pending_switch_reason = nil
    env.pending_switch_ts = 0
    env.pending_switch_cleared = false
    if reason and (now - ts) <= SWITCH_REASON_TTL_MS then
        return reason, cleared
    end
    return "other", false
end

local function snapshot_compose(env, context)
    local inp = context.input or ""
    if #inp > 0 then
        env.last_code = inp
        if #inp >= #(env.peak_code or "") then
            env.peak_code = inp
        end
    end
    local comp = context.composition
    if comp and not comp:empty() then
        local seg = comp:back()
        if seg then
            local idx = seg.selected_index or 0
            env.last_sel_idx = idx
            local ps = env.page_size or 8
            local cur_page = math.floor(idx / ps)
            if cur_page ~= env.last_page then
                env.page_turns = env.page_turns + 1
                env.last_page = cur_page
            end
        end
    end
end

local M = {}

function M.init(env)
    local home = os.getenv("HOME") or ""
    env.log_dir = home .. "/code/input-analyze/data/" .. get_host_id()
    if not dir_ready then
        os.execute('mkdir -p "' .. env.log_dir .. '"')
        dir_ready = true
    end

    local cfg = env.engine.schema.config
    env.page_size = (cfg and cfg:get_int("menu/page_size")) or 8

    local now = get_time_ms()
    next_sid = next_sid + 1
    env.sid = next_sid
    env.init_ms = now
    if shared_last_flush_ms == 0 then
        shared_last_flush_ms = now
    end

    local ctx = env.engine.context
    env.last_ascii = ctx:get_option("ascii_mode") and true or false
    env.last_punct_ascii = ctx:get_option("ascii_punct") and true or false
    env.mode_start_ms = now
    env.en_keys = 0
    env.en_bs = 0
    env.en_ctrl_w = 0
    env.shift_candidate = nil

    env.last_commit_ms = 0
    env.last_commit_text = nil
    env.last_commit_code = nil
    env.last_commit_auto = false
    env.pending_clear_reason = nil
    env.commit_just_happened = false

    env.pending_switch_reason = nil
    env.pending_switch_ts = 0
    env.pending_switch_cleared = false

    reset_compose(env)

    env.update_conn = ctx.update_notifier:connect(function(c)
        local t = get_time_ms()
        if c:is_composing() then
            if not env.composing then
                env.composing = true
                env.compose_start_ms = t
                env.compose_bs = 0
                env.page_turns = 0
                env.last_page = 0
            end
            snapshot_compose(env, c)
            env.commit_just_happened = false
        else
            if env.composing then
                if not env.commit_just_happened and #env.last_code > 0 then
                    local reason = env.pending_clear_reason or "other"
                    if env.compose_bs > 0 and reason == "other" then
                        reason = "bs_empty"
                    end
                    local cleared_code = env.last_code
                    if reason == "bs_empty" and #(env.peak_code or "") > #cleared_code then
                        cleared_code = env.peak_code
                    end
                    push_event(env, {
                        e = "clear",
                        t = t,
                        code = cleared_code,
                        bs = env.compose_bs,
                        dur = env.compose_start_ms and (t - env.compose_start_ms) or 0,
                        reason = reason,
                    })
                end
                env.pending_clear_reason = nil
                env.commit_just_happened = false
                reset_compose(env)
            end
        end
    end)

    env.commit_conn = ctx.commit_notifier:connect(function(c)
        local t = get_time_ms()
        local text = c:get_commit_text() or ""
        if #text == 0 then
            return
        end
        local sel = env.last_select_key or "auto"
        local idx = env.last_sel_idx or 0
        if sel == ";" then
            idx = (env.last_page or 0) * (env.page_size or 8) + 1
        elseif sel:match("^[1-9]$") then
            idx = (env.last_page or 0) * (env.page_size or 8) + (tonumber(sel) - 1)
        end
        local dur = env.compose_start_ms and (t - env.compose_start_ms) or 0
        local code = env.last_code or ""
        push_event(env, {
            e = "commit",
            t = t,
            text = text,
            code = code,
            bs = env.compose_bs,
            dur = dur,
            sel = sel,
            idx = idx,
            pages = env.page_turns,
        })
        -- Only word/char commits (with alphabetic code) participate in regret tracking.
        if code:find("%a") then
            env.last_commit_ms = t
            env.last_commit_text = text
            env.last_commit_code = code
            env.last_commit_auto = (sel == "auto" and #code >= 4)
        else
            env.last_commit_auto = false
        end
        env.commit_just_happened = true
    end)

    env.option_conn = ctx.option_update_notifier:connect(function(c, name)
        local t = get_time_ms()
        if name == "ascii_mode" then
            local cur = c:get_option("ascii_mode") and true or false
            if cur ~= env.last_ascii then
                local reason, cleared = consume_switch_reason(env, t)
                -- Ignore initial app_options sync right after session init (e.g. kitty/Raycast default ascii_mode).
                if reason == "other" and (t - (env.init_ms or 0)) <= INIT_SYNC_WINDOW_MS then
                    env.last_ascii = cur
                    env.mode_start_ms = t
                    return
                end
                local dur = t - (env.mode_start_ms or t)
                local ev = {
                    e = "switch",
                    t = t,
                    to = cur and "en" or "zh",
                    by = reason,
                    dur = dur,
                    cleared = cleared or nil,
                }
                if not cur then
                    -- Leaving English mode: attach aggregate counts (no plaintext).
                    ev.en_keys = env.en_keys
                    ev.en_bs = env.en_bs
                    ev.en_ctrl_w = env.en_ctrl_w
                    env.en_keys = 0
                    env.en_bs = 0
                    env.en_ctrl_w = 0
                end
                push_event(env, ev)
                env.last_ascii = cur
                env.mode_start_ms = t
            end
        elseif name == "ascii_punct" then
            local cur = c:get_option("ascii_punct") and true or false
            if cur ~= env.last_punct_ascii then
                push_event(env, {
                    e = "punct_switch",
                    t = t,
                    to = cur and "en" or "zh",
                })
                env.last_punct_ascii = cur
            end
        end
    end)
end

function M.fini(env)
    flush_buffer(env, true)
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
    local ctx = env.engine.context
    local code = key.keycode
    local now = get_time_ms()
    local is_ctrl = key:ctrl() and not key:alt() and not key:super() and not key:shift()
    local is_alt = key:alt() and not key:ctrl() and not key:super() and not key:shift()
    local is_plain_mod = not key:ctrl() and not key:alt() and not key:super()
    local composing = ctx:is_composing()
    local is_ascii = ctx:get_option("ascii_mode") and true or false

    -- Track Shift_L / Shift_R tap candidates across press -> release.
    if code == KEY_SHIFT_L or code == KEY_SHIFT_R then
        if key:release() then
            if env.shift_candidate == code then
                local label = (code == KEY_SHIFT_L) and "shift_l" or "shift_r"
                set_pending_switch(env, label, composing)
            end
            env.shift_candidate = nil
        else
            if is_plain_mod then
                env.shift_candidate = code
            end
        end
        return kNoop
    end

    if key:release() then
        return kNoop
    end

    -- Any other keypress cancels a pending Shift tap.
    env.shift_candidate = nil

    -- Track accidental Space right after a 4-code auto-commit (matches vim_mode.lua debounce).
    if code == KEY_SPACE and is_plain_mod and not key:shift() then
        if not is_ascii and not composing and env.last_commit_auto then
            local after = now - (env.last_commit_ms or 0)
            env.last_commit_auto = false
            if after >= 0 and after <= AUTO_SPACE_OBSERVE_MS then
                push_event(env, {
                    e = "ghost_space",
                    t = now,
                    after_ms = after,
                    prev_text = env.last_commit_text,
                    prev_code = env.last_commit_code,
                    swallowed = (after <= AUTO_SPACE_DEBOUNCE_MS),
                })
            end
            return kNoop
        end
        env.last_commit_auto = false
    elseif not MODIFIER_KEYS[code] then
        env.last_commit_auto = false
    end

    -- Switch trigger keys (before vim_mode / ascii_composer act on them).
    if code == KEY_ESCAPE then
        bump_func_key(is_ascii, "esc")
        if not is_ascii and (ctx:get_option("vim_mode") or ctx:get_option("term_app_kitty")) then
            set_pending_switch(env, "esc", composing)
        end
        if composing then
            env.pending_clear_reason = "esc"
        end
        flush_buffer(env, false)
        return kNoop
    end

    if code == KEY_CAPS_LOCK then
        set_pending_switch(env, "caps", composing)
        if composing then
            env.pending_clear_reason = "caps"
        end
        return kNoop
    end

    if code == KEY_EISU_TOGGLE then
        set_pending_switch(env, "eisu", composing)
        if composing then
            env.pending_clear_reason = "eisu"
        end
        return kNoop
    end

    -- Karabiner Left Command tap (F18 -> force EN) / Right Command tap (F19 -> force ZH).
    if code == KEY_F18 and is_plain_mod and not key:shift() then
        if not is_ascii then
            set_pending_switch(env, "cmd_l", composing)
        end
        if composing then
            env.pending_clear_reason = "cmd_l"
        end
        return kNoop
    end

    if code == KEY_F19 and is_plain_mod and not key:shift() then
        if is_ascii then
            set_pending_switch(env, "cmd_r", composing)
        end
        return kNoop
    end

    -- Word delete: Ctrl+W (terminal) or Option+BackSpace (GUI via Karabiner Ctrl+W).
    if (code == KEY_W and is_ctrl) or (code == KEY_BACKSPACE and is_alt) then
        if composing then
            env.pending_clear_reason = "ctrl_w"
        else
            if is_ascii then
                env.en_ctrl_w = env.en_ctrl_w + 1
            end
            local ev = {
                e = "bs",
                t = now,
                mode = is_ascii and "en" or "zh",
                key = "ctrl_w",
            }
            local after = now - (env.last_commit_ms or 0)
            if env.last_commit_ms > 0 and after >= 0 and after <= REGRET_WINDOW_MS then
                ev.after_ms = after
                ev.prev_t = env.last_commit_ms
                ev.prev_text = env.last_commit_text
                ev.prev_code = env.last_commit_code
            end
            push_event(env, ev)
        end
        return kNoop
    end

    -- BackSpace handling.
    if code == KEY_BACKSPACE and is_plain_mod then
        if composing then
            env.compose_bs = env.compose_bs + 1
        else
            if is_ascii then
                env.en_bs = env.en_bs + 1
            end
            local ev = {
                e = "bs",
                t = now,
                mode = is_ascii and "en" or "zh",
                key = "bs",
            }
            local after = now - (env.last_commit_ms or 0)
            if env.last_commit_ms > 0 and after >= 0 and after <= REGRET_WINDOW_MS then
                ev.after_ms = after
                ev.prev_t = env.last_commit_ms
                ev.prev_text = env.last_commit_text
                ev.prev_code = env.last_commit_code
            end
            push_event(env, ev)
        end
        return kNoop
    end

    -- Any other ctrl/alt/super combo key (record key name only, never plain chars).
    local combo = format_hotkey(key)
    if combo then
        push_event(env, {
            e = "hotkey",
            t = now,
            k = combo,
            mode = is_ascii and "en" or "zh",
            comp = composing or nil,
        })
        return kNoop
    end

    -- Track non-modifier functional & navigation keys in an aggregate bucket (no spam per keypress).
    if is_plain_mod then
        local fname = TRACKED_FUNC_KEYS[code]
        if fname then
            if key:shift() and (fname == "enter" or fname == "tab") then
                fname = "shift+" .. fname
            end
            bump_func_key(is_ascii, fname)
        end
    end

    -- English mode: ONLY count plain keys, NEVER store characters.
    if is_ascii then
        if is_plain_ascii_key(key) or code == KEY_SPACE then
            env.en_keys = env.en_keys + 1
        end
        flush_buffer(env, false)
        return kNoop
    end

    -- Chinese mode: tag likely commit/selection trigger key.
    if is_plain_mod then
        if composing then
            if code == KEY_SPACE then
                env.last_select_key = "space"
                env.last_semicolon_ms = 0
            elseif code == KEY_SEMICOLON then
                env.last_select_key = ";"
                env.last_semicolon_ms = now
            elseif code == KEY_RETURN or code == KEY_KP_ENTER then
                env.last_select_key = "enter"
                env.last_semicolon_ms = 0
            elseif is_digit_1_to_9(code) then
                -- Preserve ";" when key_binder re-dispatches "2" for semicolon-as-2nd.
                if not (code == 0x32 and env.last_select_key == ";" and (now - (env.last_semicolon_ms or 0)) <= 50) then
                    env.last_select_key = string.char(code)
                    env.last_semicolon_ms = 0
                end
            elseif is_alpha_lower(code) then
                -- If this key causes auto-select (4-code unique), sel stays "auto".
                env.last_select_key = "auto"
                env.last_semicolon_ms = 0
            elseif code == KEY_MINUS or code == KEY_EQUAL or code == KEY_COMMA
                or code == KEY_PERIOD or code == KEY_PAGE_UP or code == KEY_PAGE_DOWN
                or code == KEY_BRACKET_LEFT or code == KEY_BRACKET_RIGHT then
                -- Paging keys do not finalize selection label.
            else
                env.last_select_key = "other"
                env.last_semicolon_ms = 0
            end
        elseif is_alpha_lower(code) then
            env.last_select_key = "auto"
            env.last_semicolon_ms = 0
        end
    end

    flush_buffer(env, false)
    return kNoop
end

return M
