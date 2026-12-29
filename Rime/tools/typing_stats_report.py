#!/usr/bin/env python3
"""Analyze ~/code/input-analyze/data/*.jsonl collected by lua/typing_stats.lua."""

import argparse
import collections
import datetime
import json
import os
import sys

DEFAULT_LOG_DIR = os.path.expanduser("~/code/input-analyze/data")
DEFAULT_DICT_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "moran_fixed_simp.dict.yaml",
)
REGRET_WINDOW_MS = 2000
IDLE_GAP_MS = 10000
FLAP_WINDOW_MS = 3000
INIT_SWITCH_MAX_MS = 50
CLOCK_RESET_DROP_MS = 600000


def is_word_code(code):
    return bool(code) and not code.startswith(";") and any(ch.isalpha() for ch in code)


def sort_monotonic_runs(day_events):
    """Sort minor multi-session out-of-order timestamps while preserving clock resets."""
    runs = []
    cur = []
    max_t = -1
    for ev in day_events:
        t = ev.get("t", 0)
        if cur and max_t - t > CLOCK_RESET_DROP_MS:
            cur.sort(key=lambda e: e.get("t", 0))
            runs.extend(cur)
            cur = [ev]
            max_t = t
        else:
            cur.append(ev)
            if t > max_t:
                max_t = t
    if cur:
        cur.sort(key=lambda e: e.get("t", 0))
        runs.extend(cur)
    return runs


def load_dict(dict_path):
    code_to_words = collections.defaultdict(list)
    word_to_codes = collections.defaultdict(list)
    if not os.path.exists(dict_path):
        return code_to_words, word_to_codes
    in_body = False
    with open(dict_path, encoding="utf-8") as f:
        for line in f:
            s = line.rstrip("\n")
            if s == "...":
                in_body = True
                continue
            if not in_body or not s or s.startswith("#"):
                continue
            parts = s.split("\t")
            if len(parts) >= 2:
                w, c = parts[0], parts[1]
                code_to_words[c].append(w)
                word_to_codes[w].append(c)
    return code_to_words, word_to_codes


def actual_keys_for_entry(w, c, code_to_words):
    ws = code_to_words.get(c, [])
    if w in ws:
        r = ws.index(w) + 1
        if len(c) == 4 and len(ws) == 1 and r == 1:
            return len(c), r, len(ws)
        if r <= 8:
            return len(c) + 1, r, len(ws)
        return len(c) + 1 + (r - 1) // 8, r, len(ws)
    return len(c) + 1, 0, len(ws)


def _load_jsonl_runs(path, host, day):
    day_events = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if not s:
                continue
            try:
                ev = json.loads(s)
            except json.JSONDecodeError:
                continue
            ev["_host"] = host
            ev["_day"] = day
            day_events.append(ev)
    return sort_monotonic_runs(day_events)


def load_events(log_dir, dates, host_filter=None):
    events = []
    if not os.path.isdir(log_dir):
        return events

    # Collect per-host directories plus legacy flat files (data/YYYY-MM-DD.jsonl).
    host_dirs = []
    for entry in sorted(os.listdir(log_dir)):
        if entry.startswith("."):
            continue
        p = os.path.join(log_dir, entry)
        if os.path.isdir(p):
            host_dirs.append((entry, p))

    sources = [("legacy", log_dir)] + host_dirs
    for host, base_dir in sources:
        if host_filter and host != host_filter:
            continue
        for d in dates:
            path = os.path.join(base_dir, f"{d}.jsonl")
            if not os.path.exists(path):
                continue
            events.extend(_load_jsonl_runs(path, host, d))
    return events


def select_dates(log_dir, days, exact_date):
    if exact_date:
        return [exact_date]
    today = datetime.date.today()
    return [(today - datetime.timedelta(days=i)).isoformat() for i in range(days - 1, -1, -1)]


def analyze(events, code_to_words, word_to_codes):
    all_commits = [e for e in events if e.get("e") == "commit"]
    commits = [e for e in all_commits if is_word_code(e.get("code", ""))]
    punct_commits = len(all_commits) - len(commits)
    clears = [e for e in events if e.get("e") == "clear"]
    bs_events = [e for e in events if e.get("e") == "bs"]
    ghost_spaces = [e for e in events if e.get("e") == "ghost_space"]
    ghost_swallowed = [e for e in ghost_spaces if e.get("swallowed")]
    ghost_passed = [e for e in ghost_spaces if not e.get("swallowed")]
    ghost_words = collections.Counter(
        (e.get("prev_text", ""), e.get("prev_code", ""))
        for e in ghost_swallowed
        if e.get("prev_text")
    )
    raw_switches = [e for e in events if e.get("e") == "switch"]
    # Separate system/app_options sync switches (by=other) from active key switches.
    switches = [e for e in raw_switches if e.get("by", "other") != "other"]
    ignored_init_switches = sum(
        1 for e in raw_switches
        if e.get("by", "other") == "other" and e.get("dur", 0) <= INIT_SWITCH_MAX_MS
    )
    ignored_mid_switches = len(raw_switches) - len(switches) - ignored_init_switches

    total_commits = len(commits)
    total_chars = sum(len(e.get("text", "")) for e in commits)
    total_code_keys = sum(len(e.get("code", "")) for e in commits)
    total_compose_bs = sum(e.get("bs", 0) for e in commits)
    commits_with_bs = sum(1 for e in commits if e.get("bs", 0) > 0)
    total_pages = sum(e.get("pages", 0) for e in commits)

    # Estimate actual keystrokes (including select key & compose backspaces)
    total_keys_with_sel = 0
    for e in commits:
        clen = len(e.get("code", ""))
        sel = e.get("sel", "auto")
        extra = 0 if sel == "auto" else 1
        total_keys_with_sel += clen + extra + e.get("bs", 0) + e.get("pages", 0)

    # Active typing speed (exclude idle gaps > 10s, cross-host/day boundaries, and clock resets)
    active_ms = 0
    prev_t = None
    prev_group = None
    for e in commits:
        t = e.get("t", 0)
        dur = max(0, e.get("dur", 0))
        group = (e.get("_host"), e.get("_day"))
        if prev_t is None or group != prev_group or t < prev_t or (t - prev_t) > IDLE_GAP_MS:
            active_ms += dur
        else:
            active_ms += (t - prev_t)
        prev_t = t
        prev_group = group
    cpm = (total_chars / (active_ms / 60000.0)) if active_ms > 0 else 0.0

    # Selection distribution
    sel_dist = collections.Counter(e.get("sel", "auto") for e in commits)
    idx_buckets = collections.Counter()
    for e in commits:
        sel = e.get("sel", "auto")
        idx = e.get("idx", 0)
        if idx == 0:
            if sel == ";":
                idx = 1
            elif sel.isdigit() and "1" <= sel <= "9":
                idx = int(sel) - 1
        if idx == 0:
            idx_buckets["首选(1)"] += 1
        elif idx == 1:
            idx_buckets["次选(2)"] += 1
        elif idx < 8:
            idx_buckets["第3-8选"] += 1
        else:
            idx_buckets["翻页(9+)"] += 1

    # Clears by reason
    clear_reasons = collections.Counter(e.get("reason", "other") for e in clears)

    # Post-commit backspace (regret) - deduplicate by committed word (prev_t or fallback approx)
    zh_bs = [e for e in bs_events if e.get("mode") == "zh"]
    en_bs = [e for e in bs_events if e.get("mode") == "en"]
    regret_keys = 0
    seen_regrets = set()
    regret_words = collections.Counter()
    for e in bs_events:
        if "after_ms" not in e or not (0 <= e["after_ms"] <= REGRET_WINDOW_MS):
            continue
        prev_text = e.get("prev_text", "")
        prev_code = e.get("prev_code", "")
        if not is_word_code(prev_code):
            continue
        regret_keys += 1
        host = e.get("_host")
        if "prev_t" in e:
            dedup_key = (host, e.get("sid"), e["prev_t"])
        else:
            approx_commit_t = round((e.get("t", 0) - e["after_ms"]) / 50.0)
            dedup_key = (host, e.get("sid"), approx_commit_t, prev_text, prev_code)
        if dedup_key not in seen_regrets:
            seen_regrets.add(dedup_key)
            if prev_text:
                regret_words[(prev_text, prev_code)] += 1

    # Mode switching (active key switches only; track recoveries from by=other separately)
    last_raw_en_by_sid = {}
    sw_to_en = []
    sw_to_zh = []
    empty_en = []
    en_durs = []
    sync_recover_to_zh = 0
    for e in raw_switches:
        session_key = (e.get("_host"), e.get("sid"))
        to = e.get("to")
        by = e.get("by", "other")
        if by == "other":
            if to == "en":
                last_raw_en_by_sid[session_key] = "other"
            elif to == "zh":
                last_raw_en_by_sid.pop(session_key, None)
            continue
        if to == "en":
            last_raw_en_by_sid[session_key] = by
            sw_to_en.append(e)
        elif to == "zh":
            prev_en_by = last_raw_en_by_sid.get(session_key)
            last_raw_en_by_sid.pop(session_key, None)
            if prev_en_by == "other":
                sync_recover_to_zh += 1
                continue
            sw_to_zh.append(e)
            if e.get("en_keys", 0) == 0:
                empty_en.append(e)
            if e.get("dur", 0) >= 0:
                en_durs.append(e.get("dur", 0))
    sw_by = collections.Counter(e.get("by", "other") for e in switches)
    avg_en_s = (sum(en_durs) / len(en_durs) / 1000.0) if en_durs else 0.0
    sw_cleared = sum(1 for e in switches if e.get("cleared"))

    # Flap detection: alternating active switches within 3s with no typing in between
    # (normal short EN/ZH mixed typing within 3s is counted separately as short_mix).
    flaps = 0
    short_mix = 0
    last_sw_by_sid = {}
    zh_typed_since_sw = {}
    for e in events:
        et = e.get("e")
        session_key = (e.get("_host"), e.get("sid"))
        if et == "commit":
            zh_typed_since_sw[session_key] = True
            continue
        if et != "switch" or e.get("by", "other") == "other":
            continue
        prev = last_sw_by_sid.get(session_key)
        if prev is not None:
            dt = e.get("t", 0) - prev.get("t", 0)
            if 0 <= dt <= FLAP_WINDOW_MS and e.get("to") != prev.get("to"):
                if e.get("to") == "zh":
                    if e.get("en_keys", 0) == 0:
                        flaps += 1
                    else:
                        short_mix += 1
                else:
                    if not zh_typed_since_sw.get(session_key):
                        flaps += 1
                    else:
                        short_mix += 1
        last_sw_by_sid[session_key] = e
        zh_typed_since_sw[session_key] = False

    # Missed shorter codes (from live commits)
    missed = collections.defaultdict(lambda: [0, 0])  # (w, used_c, best_label) -> [cnt, saved]
    total_saved = 0
    for e in commits:
        w = e.get("text", "")
        c = e.get("code", "")
        if not w or not c or c.startswith(";"):
            continue
        cur_ak, _, _ = actual_keys_for_entry(w, c, code_to_words)
        best_ak = cur_ak
        best_c = c
        best_r = 1
        for sc in word_to_codes.get(w, []):
            if sc.startswith(";"):
                continue
            sk, sr, _ = actual_keys_for_entry(w, sc, code_to_words)
            if sk < best_ak or (sk == best_ak and len(sc) < len(best_c)):
                best_ak, best_c, best_r = sk, sc, sr
        if best_ak < cur_ak:
            best_label = best_c if best_r <= 1 else f"{best_c}{best_r}"
            key = (w, c, best_label)
            missed[key][0] += 1
            missed[key][1] += cur_ak - best_ak
            total_saved += cur_ak - best_ak

    missed_top = sorted(
        [(saved, cnt, w, c, bc) for (w, c, bc), (cnt, saved) in missed.items()],
        reverse=True,
    )[:10]

    # Composing backspace hotspots (by code prefix/full code)
    bs_codes = collections.Counter()
    for e in commits:
        if e.get("bs", 0) > 0 and e.get("code"):
            bs_codes[e["code"]] += e["bs"]
    for e in clears:
        if e.get("reason") == "bs_empty" and e.get("code"):
            code = e["code"]
            bs_cnt = e.get("bs", 1)
            # Skip legacy truncated bs_empty logs where multiple backspaces left only 1 char.
            if len(code) == 1 and bs_cnt > 1:
                continue
            bs_codes[code] += max(1, bs_cnt)

    # Hotkey usage (merge explicit hotkey events + ctrl+space + ctrl+w without double counting)
    hotkey_stats = collections.defaultdict(lambda: [0, 0, 0])  # total, zh, en
    for e in events:
        et = e.get("e")
        if et == "hotkey":
            k = e.get("k", "")
            m = e.get("mode", "")
            if k:
                hotkey_stats[k][0] += 1
                if m == "zh":
                    hotkey_stats[k][1] += 1
                elif m == "en":
                    hotkey_stats[k][2] += 1
        elif et == "switch" and e.get("by") == "ctrl_space":
            hotkey_stats["ctrl+space"][0] += 1
            # Switching to en happened while in zh; switching to zh happened while in en
            if e.get("to") == "en":
                hotkey_stats["ctrl+space"][1] += 1
            else:
                hotkey_stats["ctrl+space"][2] += 1
        elif et == "bs" and e.get("key") == "ctrl_w":
            hotkey_stats["ctrl+w"][0] += 1
            if e.get("mode") == "zh":
                hotkey_stats["ctrl+w"][1] += 1
            else:
                hotkey_stats["ctrl+w"][2] += 1
        elif et == "clear" and e.get("reason") == "ctrl_w":
            hotkey_stats["ctrl+w"][0] += 1
            hotkey_stats["ctrl+w"][1] += 1
    hotkey_top = sorted(
        [(tot, k, zh, en) for k, (tot, zh, en) in hotkey_stats.items()],
        reverse=True,
    )[:15]

    # Functional & navigation key buckets (enter, shift+enter, tab, esc, del, arrows, etc.)
    func_stats = collections.defaultdict(lambda: [0, 0, 0])  # total, zh, en
    for e in events:
        if e.get("e") != "keys":
            continue
        for k, cnt in (e.get("zh") or {}).items():
            func_stats[k][0] += cnt
            func_stats[k][1] += cnt
        for k, cnt in (e.get("en") or {}).items():
            func_stats[k][0] += cnt
            func_stats[k][2] += cnt
    func_top = sorted(
        [(tot, k, zh, en) for k, (tot, zh, en) in func_stats.items()],
        reverse=True,
    )

    hosts = sorted({e["_host"] for e in events if e.get("_host")})

    return {
        "hosts": hosts,
        "total_commits": total_commits,
        "punct_commits": punct_commits,
        "total_chars": total_chars,
        "total_code_keys": total_code_keys,
        "total_keys_with_sel": total_keys_with_sel,
        "active_sec": active_ms / 1000.0,
        "cpm": cpm,
        "avg_code_len": (total_code_keys / total_chars) if total_chars else 0.0,
        "kspc": (total_keys_with_sel / total_chars) if total_chars else 0.0,
        "total_compose_bs": total_compose_bs,
        "commits_with_bs": commits_with_bs,
        "total_pages": total_pages,
        "sel_dist": sel_dist,
        "idx_buckets": idx_buckets,
        "clears_total": len(clears),
        "clear_reasons": clear_reasons,
        "zh_bs_count": len(zh_bs),
        "en_bs_count": len(en_bs),
        "regret_count": len(seen_regrets),
        "regret_keys": regret_keys,
        "regret_words": regret_words.most_common(10),
        "ghost_space_swallowed": len(ghost_swallowed),
        "ghost_space_passed": len(ghost_passed),
        "ghost_space_words": ghost_words.most_common(8),
        "sw_total": len(switches),
        "ignored_init_switches": ignored_init_switches,
        "ignored_mid_switches": ignored_mid_switches,
        "sync_recover_to_zh": sync_recover_to_zh,
        "sw_to_en": len(sw_to_en),
        "sw_to_zh": len(sw_to_zh),
        "sw_by": sw_by,
        "empty_en": len(empty_en),
        "avg_en_s": avg_en_s,
        "sw_cleared": sw_cleared,
        "flaps": flaps,
        "short_mix": short_mix,
        "total_saved": total_saved,
        "missed_top": missed_top,
        "bs_codes_top": bs_codes.most_common(10),
        "hotkey_top": hotkey_top,
        "func_top": func_top,
    }


def render_report(stats, label):
    lines = [f"=== Rime 打字习惯报告 ({label}) ===", ""]
    if (
        stats["total_commits"] == 0
        and stats["sw_total"] == 0
        and stats["zh_bs_count"] == 0
        and stats["en_bs_count"] == 0
        and not stats["func_top"]
    ):
        lines.append("暂无统计数据。继续打字一会儿（事件攒批或空闲 5 秒后落盘），再来运行本脚本。")
        return "\n".join(lines)

    lines.append("【1. 总览】")
    if stats.get("hosts"):
        lines.append(f"  数据来源: {', '.join(stats['hosts'])}")
    lines.append(f"  中文上屏: {stats['total_commits']} 次 / {stats['total_chars']} 字 (另含标点 {stats['punct_commits']} 次)")
    lines.append(f"  活跃打字时长: {stats['active_sec']:.1f} 秒 | 实时速度: {stats['cpm']:.1f} 字/分钟")
    lines.append(f"  纯码长: {stats['avg_code_len']:.3f} 码/字 | 实际键/字(含选重/退格/翻页): {stats['kspc']:.3f}")
    if stats["total_commits"] > 0:
        idx_s = ", ".join(f"{k}:{v}({v/stats['total_commits']*100:.1f}%)" for k, v in stats["idx_buckets"].items())
        lines.append(f"  候选位置: {idx_s}")
        lines.append(f"  翻页次数: {stats['total_pages']} | 上屏方式: {dict(stats['sel_dist'])}")

    lines.append("")
    lines.append("【2. 退格与反悔】")
    bs_rate = (stats["commits_with_bs"] / stats["total_commits"] * 100) if stats["total_commits"] else 0.0
    reg_rate = (stats["regret_count"] / stats["total_commits"] * 100) if stats["total_commits"] else 0.0
    lines.append(f"  编码中退格: {stats['total_compose_bs']} 次 (涉及 {stats['commits_with_bs']} 次上屏, 改码率 {bs_rate:.1f}%)")
    lines.append(f"  清空候选框: {stats['clears_total']} 次 {dict(stats['clear_reasons'])}")
    lines.append(f"  非编码退格/Ctrl+W: 中文态 {stats['zh_bs_count']} 次 | 西文态 {stats['en_bs_count']} 次")
    lines.append(f"  上屏后 2s 内反悔: {stats['regret_count']} 词 (反悔率 {reg_rate:.1f}%, 共按 {stats['regret_keys']} 次退格)")
    if stats["regret_words"]:
        rw = ", ".join(f"{w}({c}):{n}" for (w, c), n in stats["regret_words"])
        lines.append(f"  常反悔词: {rw}")
    if stats["bs_codes_top"]:
        bc = ", ".join(f"{c}:{n}" for c, n in stats["bs_codes_top"])
        lines.append(f"  易错编码(编码中退格/删空): {bc}")
    if stats["ghost_space_swallowed"] or stats["ghost_space_passed"]:
        lines.append(
            f"  自动上屏后多余空格: 已拦截 {stats['ghost_space_swallowed']} 次 (≤300ms)"
            f" | 放行 {stats['ghost_space_passed']} 次 (300~1000ms)"
        )
        if stats["ghost_space_words"]:
            gw = ", ".join(f"{w}({c}):{n}" for (w, c), n in stats["ghost_space_words"])
            lines.append(f"  常多按空格词: {gw}")

    lines.append("")
    lines.append("【3. 中英文切换】")
    empty_rate = (stats["empty_en"] / stats["sw_to_zh"] * 100) if stats["sw_to_zh"] else 0.0
    note_parts = []
    if stats["ignored_init_switches"]:
        note_parts.append(f"初始化 {stats['ignored_init_switches']}")
    if stats["ignored_mid_switches"]:
        note_parts.append(f"状态同步 {stats['ignored_mid_switches']}")
    extra = f", 已过滤: {' / '.join(note_parts)}" if note_parts else ""
    recover = f" / 同步后手切回 {stats['sync_recover_to_zh']}" if stats["sync_recover_to_zh"] else ""
    lines.append(f"  主动切换: {stats['sw_total']} 次 (中→英 {stats['sw_to_en']} / 英→中 {stats['sw_to_zh']}{recover}{extra})")
    lines.append(f"  触发键: {dict(stats['sw_by'])}")
    lines.append(f"  空切(进英文没敲键就回中文): {stats['empty_en']} 次 ({empty_rate:.1f}%)")
    lines.append(
        f"  英文段平均停留: {stats['avg_en_s']:.1f} 秒"
        f" | 3s内真抖动(空切/误切): {stats['flaps']} 次"
        f" (短混输 {stats['short_mix']} 次)"
        f" | 切换时清框: {stats['sw_cleared']} 次"
    )

    if stats["missed_top"]:
        lines.append("")
        lines.append(f"【4. 丢简码 Top 10 (共可省 {stats['total_saved']} 键)】")
        for saved, cnt, w, c, bc in stats["missed_top"]:
            lines.append(f"  -{saved:3d}键 ({cnt:2d}次) {w}: {c} -> {bc}")

    if stats["hotkey_top"]:
        lines.append("")
        lines.append("【5. 组合键 Top 15 (直达 Rime)】")
        for tot, k, zh, en in stats["hotkey_top"]:
            lines.append(f"  {k:16s} {tot:4d} 次 (中文:{zh} / 西文:{en})")

    if stats["func_top"]:
        lines.append("")
        lines.append("【6. 功能键与导航键】")
        for tot, k, zh, en in stats["func_top"]:
            lines.append(f"  {k:16s} {tot:4d} 次 (中文:{zh} / 西文:{en})")

    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="Analyze Rime typing stats logs.")
    parser.add_argument("--log-dir", default=DEFAULT_LOG_DIR)
    parser.add_argument("--dict", default=DEFAULT_DICT_PATH)
    parser.add_argument("--days", type=int, default=1, help="Look back N days (default: 1 = today)")
    parser.add_argument("--date", default=None, help="Exact date YYYY-MM-DD")
    parser.add_argument("--host", default=None, help="Filter by host directory name (or 'legacy')")
    args = parser.parse_args()

    dates = select_dates(args.log_dir, args.days, args.date)
    events = load_events(args.log_dir, dates, host_filter=args.host)
    c2w, w2c = load_dict(args.dict)
    stats = analyze(events, c2w, w2c)
    label = dates[0] if len(dates) == 1 else f"{dates[0]} ~ {dates[-1]}"
    if args.host:
        label = f"{label} / {args.host}"
    print(render_report(stats, label))


if __name__ == "__main__":
    main()
