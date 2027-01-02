#Requires AutoHotkey v2.0
#SingleInstance Force
InstallKeybdHook()
InstallMouseHook()
A_MenuMaskKey := "vkE8"
A_IconTip := "Rime 中英切换 (左Alt=英文 / 右Alt=中文)"

; 模拟 Mac Karabiner：
;   左 Alt 单按 -> F18（Rime vim_mode.lua 强制英文，幂等）
;   右 Alt 单按 -> F19（Rime vim_mode.lua 强制中文，幂等）
; 组合键（如 Alt+Tab / Alt+F4 / Alt+点击 / Ctrl+Alt+...）与长按均不受影响。

global TAP_MAX_MS := 350
global lalt_held := false
global lalt_tick := 0
global ralt_held := false
global ralt_tick := 0

NoOtherModsDown() {
    return !GetKeyState("Ctrl", "P")
        && !GetKeyState("Shift", "P")
        && !GetKeyState("LWin", "P")
        && !GetKeyState("RWin", "P")
}

~*LAlt:: {
    global lalt_held, lalt_tick
    if !lalt_held {
        lalt_held := true
        lalt_tick := A_TickCount
        if NoOtherModsDown() {
            SendInput("{Blind}{vkE8}")
        }
    }
}

~*LAlt up:: {
    global lalt_held, lalt_tick, TAP_MAX_MS
    elapsed := A_TickCount - lalt_tick
    was_held := lalt_held
    lalt_held := false
    if was_held && elapsed < TAP_MAX_MS && NoOtherModsDown()
        && (A_PriorKey = "LAlt" || A_PriorKey = "vkE8") {
        SendInput("{F18}")
    }
}

~*RAlt:: {
    global ralt_held, ralt_tick
    if !ralt_held {
        ralt_held := true
        ralt_tick := A_TickCount
        if NoOtherModsDown() {
            SendInput("{Blind}{vkE8}")
        }
    }
}

~*RAlt up:: {
    global ralt_held, ralt_tick, TAP_MAX_MS
    elapsed := A_TickCount - ralt_tick
    was_held := ralt_held
    ralt_held := false
    if was_held && elapsed < TAP_MAX_MS && NoOtherModsDown()
        && (A_PriorKey = "RAlt" || A_PriorKey = "vkE8") {
        SendInput("{F19}")
    }
}
