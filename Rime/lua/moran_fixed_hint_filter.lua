-- moran_fixed_hint_filter.lua
-- 基于真实码表（moran_fixed_simp）校准单字辅助码拆字提示（含反查模式），并修复单字简码提示被 chaifen 覆盖的问题。

local M = {}

local MAJOR_SEP = " ¦ "

local function first_radical_token(rad)
    if not rad or #rad == 0 then
        return ""
    end
    if rad:sub(1, 1) == "{" then
        local braced = rad:match("^(%b{})")
        if braced then
            return braced
        end
    end
    local next_pos = utf8.offset(rad, 2)
    if next_pos then
        return rad:sub(1, next_pos - 1)
    end
    return rad
end

-- 按纯字面分隔符切分字符串（避免 Lua 字符类 [^...] 按字节截断 UTF-8 多字节汉字）
local function split_plain(str, sep)
    local parts = {}
    local pos = 1
    while true do
        local s, e = str:find(sep, pos, true)
        if not s then
            table.insert(parts, str:sub(pos))
            break
        end
        table.insert(parts, str:sub(pos, s - 1))
        pos = e + 1
    end
    return parts
end

-- 解析 chaifen 注释中的拆字项，如 "〔力且lq｜且力ql〕"
-- 返回: entries（拆字表，若注释不含拆字则为 nil）, other_comment（保留的非拆字注释）
local function extract_chaifen(comment)
    if not comment or #comment == 0 then
        return nil, ""
    end

    local entries = nil
    local kept_parts = {}
    local pos = 1

    while pos <= #comment do
        local ls, le = comment:find("〔", pos, true)
        if not ls then
            local tail = comment:sub(pos)
            if #tail > 0 then
                table.insert(kept_parts, tail)
            end
            break
        end
        local rs, re = comment:find("〕", le + 1, true)
        if not rs then
            table.insert(kept_parts, comment:sub(pos))
            break
        end

        if ls > pos then
            table.insert(kept_parts, comment:sub(pos, ls - 1))
        end

        local inner = comment:sub(le + 1, rs - 1)
        local parsed = {}
        local is_chaifen_block = true
        for _, part in ipairs(split_plain(inner, "｜")) do
            local trimmed = part:match("^%s*(.-)%s*$")
            local rad, aux = trimmed:match("^(.-)([a-z][a-z])$")
            -- 拆字项必含非 ASCII 字根 + 两位小写字母，避免误判 pinyinhint
            if rad and #rad > 0 and rad:find("[\128-\255]") then
                table.insert(parsed, {
                    full = trimmed,
                    rad1 = first_radical_token(rad),
                    aux1 = aux:sub(1, 1),
                    aux = aux,
                })
            else
                is_chaifen_block = false
                break
            end
        end

        if is_chaifen_block and #parsed > 0 and not entries then
            entries = parsed
        else
            table.insert(kept_parts, comment:sub(ls, re))
        end
        pos = re + 1
    end

    local other = table.concat(kept_parts):match("^%s*(.-)%s*$")
    return entries, other
end

-- 查询词库中该字/词的所有真实纯字母编码
local function lookup_real_codes(reverse, text, preedit)
    local raw = reverse:lookup(text)
    if not raw or #raw == 0 then
        return {}
    end

    local all = {}
    local non_oc = {}
    local is_oc_input = (#preedit >= 2 and preedit:sub(1, 2) == "oc")

    for code in raw:gmatch("%S+") do
        if code:match("^[a-z]+$") then
            table.insert(all, code)
            if not (code:sub(1, 2) == "oc" and #code >= 3) then
                table.insert(non_oc, code)
            end
        end
    end

    if not is_oc_input and #non_oc > 0 then
        return non_oc
    end
    return all
end

-- 根据当前读音下真实存在的 3/4 码，裁剪/校准拆字提示
local function build_accurate_chaifen(cur_codes, cf_entries)
    local aux3_list, aux3_seen = {}, {}
    local aux4_list, aux4_seen = {}, {}
    local covered_first = {}

    for _, code in ipairs(cur_codes) do
        if #code == 3 then
            local a1 = code:sub(3, 3)
            if not aux3_seen[a1] then
                aux3_seen[a1] = true
                table.insert(aux3_list, a1)
            end
        elseif #code == 4 then
            local a12 = code:sub(3, 4)
            if not aux4_seen[a12] then
                aux4_seen[a12] = true
                table.insert(aux4_list, a12)
                covered_first[a12:sub(1, 1)] = true
            end
        end
    end

    if #aux3_list == 0 and #aux4_list == 0 then
        return ""
    end

    local out = {}
    local out_seen = {}
    local function add(item)
        if item and #item > 0 and not out_seen[item] then
            out_seen[item] = true
            table.insert(out, item)
        end
    end

    -- 1. 先放没有对应 4 码的 3 码辅助码（短码优先，避免误导输入第 4 码）
    for _, a1 in ipairs(aux3_list) do
        if not covered_first[a1] then
            local matched = nil
            if cf_entries then
                for _, entry in ipairs(cf_entries) do
                    if entry.aux1 == a1 then
                        matched = entry.rad1 .. a1
                        break
                    end
                end
            end
            add(matched or a1)
        end
    end

    -- 2. 再放真实存在的 4 码辅助码（优先复用 chaifen 字根，不一致时退回真实编码）
    for _, a12 in ipairs(aux4_list) do
        local matched = nil
        if cf_entries then
            for _, entry in ipairs(cf_entries) do
                if entry.aux == a12 then
                    matched = entry.full
                    break
                end
            end
        end
        add(matched or a12)
    end

    if #out == 0 then
        return ""
    end
    return "〔" .. table.concat(out, "｜") .. "〕"
end

-- 过滤反查模式下可能残留的原始字母编码（避免与校准后的真实编码重复或冲突），保留拼音/Unicode 等非编码注释
local function strip_raw_code_comment(comment)
    if not comment or #comment == 0 then
        return ""
    end
    local kept = {}
    for token in comment:gmatch("%S+") do
        local is_raw_code = token:match("^[a-z]+$")
            or token:match("^[a-z]+;[a-z]+$")
            or token:match("^[a-z]+%[[a-z]+%]$")
        if not is_raw_code then
            table.insert(kept, token)
        end
    end
    return table.concat(kept, " ")
end

-- 按长度升序、同声韵母优先、字典序对编码去重排序
local function sort_unique_codes(codes, py)
    local out = {}
    local seen = {}
    for _, code in ipairs(codes) do
        if not seen[code] then
            seen[code] = true
            table.insert(out, code)
        end
    end
    table.sort(out, function(a, b)
        if #a ~= #b then
            return #a < #b
        end
        if py then
            local a_same = (a:sub(1, 2) == py)
            local b_same = (b:sub(1, 2) == py)
            if a_same ~= b_same then
                return a_same
            end
        end
        return a < b
    end)
    return out
end

-- 格式化完整真实编码提示（如 "〔jo｜jop〕"），最多展示 limit 个最短编码
local function format_full_codes(all_codes, py, limit)
    local sorted = sort_unique_codes(all_codes, py)
    local max_n = math.min(#sorted, limit or 3)
    if max_n == 0 then
        return ""
    end
    local out = {}
    for i = 1, max_n do
        table.insert(out, sorted[i])
    end
    return "〔" .. table.concat(out, "｜") .. "〕"
end

-- 构造反查模式（` 通配 / olf 两分）下的真实编码提示
local function build_reverse_comment(base_comment, all_codes, py, env)
    local cf_entries, raw_other = extract_chaifen(base_comment)
    local other_comment = strip_raw_code_comment(raw_other)
    local body = ""
    local short_str = nil

    if #all_codes == 0 then
        body = "〔无码〕"
    elseif py then
        local cur_codes = {}
        local short_codes = {}
        for _, code in ipairs(all_codes) do
            if #code >= 2 and code:sub(1, 2) == py then
                table.insert(cur_codes, code)
            end
            if #code <= 2 then
                table.insert(short_codes, code)
            end
        end

        if #cur_codes > 0 then
            body = build_accurate_chaifen(cur_codes, cf_entries)
            if #short_codes > 0 then
                short_str = table.concat(sort_unique_codes(short_codes, py), " ")
            elseif #body == 0 then
                body = format_full_codes(cur_codes, py, 3)
            end
        else
            -- 当前读音下无码（如「几」在 moran_fixed_simp 中为 jo/jop），直接展示完整真实编码
            body = format_full_codes(all_codes, nil, 3)
        end
    else
        -- 无读音前缀的反查（如 ``py、olf 两分），直接展示完整真实编码
        body = format_full_codes(all_codes, nil, 3)
    end

    if #other_comment > 0 then
        body = (#body > 0) and (body .. " " .. other_comment) or other_comment
    end

    if short_str then
        local qc_str = env.indicator .. short_str
        if #body == 0 then
            return qc_str
        elseif body == env.indicator then
            return body .. short_str
        else
            return body .. MAJOR_SEP .. qc_str
        end
    end

    return body
end

-- 提取严格比当前输入更短的真实简码（<4 码且 <#preedit）
local function get_quickcode_hint(all_codes, preedit, text_len, env)
    if not env.enable_quick_code_hint then
        return nil
    end
    if text_len == 1 and env.quick_code_hint_skip_chars then
        return nil
    end
    if #preedit <= 1 then
        return nil
    end

    local codes = {}
    local seen = {}
    for _, code in ipairs(all_codes) do
        if #code < 4 and #code < #preedit and not seen[code] then
            seen[code] = true
            table.insert(codes, code)
        end
    end
    if #codes == 0 then
        return nil
    end

    local py1 = preedit:sub(1, 1)
    table.sort(codes, function(a, b)
        if #a ~= #b then
            return #a < #b
        end
        local a_same = (a:sub(1, 1) == py1)
        local b_same = (b:sub(1, 1) == py1)
        if a_same ~= b_same then
            return a_same
        end
        return a < b
    end)

    return table.concat(codes, " ")
end

local function with_comment(cand, new_comment)
    if cand.comment == new_comment then
        return cand
    end
    local gcand = cand:get_genuine()
    if gcand == cand then
        cand.comment = new_comment
        return cand
    end
    return ShadowCandidate(gcand, cand.type, cand.text, new_comment)
end

function M.init(env)
    local config = env.engine.schema.config
    local dict = config:get_string("fixed/dictionary") or "moran_fixed_simp"
    env.reverse = ReverseLookup(dict)
    env.enable_quick_code_hint = config:get_bool("moran/enable_quick_code_hint") or false
    env.quick_code_hint_skip_chars = config:get_bool("moran/quick_code_hint_skip_chars") or false
    env.indicator = config:get_string("moran/quick_code_hint_indicator")
    if env.indicator == nil then
        env.indicator = config:get_string("moran/quick_code_indicator") or "⚡"
    end
end

function M.fini(env)
    env.reverse = nil
    collectgarbage()
end

function M.func(translation, env)
    if not env.reverse then
        for cand in translation:iter() do
            yield(cand)
        end
        return
    end

    local context = env.engine.context
    local chaifen_on = context:get_option("chaifen")
    local raw_input = context.input or ""
    -- 反查模式（` 通配 / olf 两分）按真实词库校准编码提示；造词 / 标点模式保持原样
    local is_reverse_tick = raw_input:find("`", 1, true) ~= nil
    local is_reverse_zrlf = raw_input:sub(1, 3) == "olf"
    local is_reverse_mode = is_reverse_tick or is_reverse_zrlf
    local is_skip_mode = raw_input:find("'", 1, true) ~= nil
        or raw_input:sub(1, 1) == "/"

    for cand in translation:iter() do
        if cand.type == "punct" or is_skip_mode then
            yield(cand)
            goto continue
        end

        local text = cand.text
        local text_len = utf8.len(text)
        if not text_len or text_len == 0 then
            yield(cand)
            goto continue
        end

        if is_reverse_mode then
            if text_len ~= 1 then
                yield(cand)
                goto continue
            end
            local py = is_reverse_tick and raw_input:match("^([a-z][a-z])") or nil
            local all_codes = lookup_real_codes(env.reverse, text, py or "")
            if #all_codes == 0 then
                local gcand = cand:get_genuine()
                if gcand and gcand.text and gcand.text ~= text then
                    all_codes = lookup_real_codes(env.reverse, gcand.text, py or "")
                end
            end
            local final_comment = build_reverse_comment(cand.comment or "", all_codes, py, env)
            yield(with_comment(cand, final_comment))
            goto continue
        end

        local preedit = (cand.preedit or raw_input):gsub("%s+", "")
        if not preedit:match("^[a-z]+$") then
            yield(cand)
            goto continue
        end

        local all_codes = lookup_real_codes(env.reverse, text, preedit)
        if #all_codes == 0 then
            yield(cand)
            goto continue
        end

        local base_comment = cand.comment or ""
        local qchint = get_quickcode_hint(all_codes, preedit, text_len, env)

        -- 单字且开启拆字提示：
        -- 1 码（一简字）或已有更短简码时，隐藏拆字提示减少干扰；
        -- 其余情况按当前读音的真实编码校准辅助码提示。
        if text_len == 1 and chaifen_on then
            local cf_entries, other_comment = extract_chaifen(base_comment)
            if #preedit == 1 or qchint then
                base_comment = other_comment
            else
                local cur_codes = {}
                local py = preedit:sub(1, 2)
                for _, code in ipairs(all_codes) do
                    if #code >= 2 and code:sub(1, 2) == py then
                        table.insert(cur_codes, code)
                    end
                end

                if #cur_codes > 0 then
                    local accurate = build_accurate_chaifen(cur_codes, cf_entries)
                    if #other_comment > 0 and #accurate > 0 then
                        base_comment = accurate .. " " .. other_comment
                    elseif #accurate > 0 then
                        base_comment = accurate
                    else
                        base_comment = other_comment
                    end
                end
            end
        end

        local final_comment = base_comment
        if qchint then
            local qc_str = env.indicator .. qchint
            if #final_comment == 0 then
                final_comment = qc_str
            elseif final_comment == env.indicator then
                final_comment = final_comment .. qchint
            else
                final_comment = final_comment .. MAJOR_SEP .. qc_str
            end
        end

        yield(with_comment(cand, final_comment))
        ::continue::
    end
end

return M
