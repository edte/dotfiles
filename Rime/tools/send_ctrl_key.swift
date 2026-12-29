import Carbon.HIToolbox
import CoreGraphics
import Darwin

guard CommandLine.arguments.count >= 2 else {
    exit(1)
}

let keyCode: CGKeyCode
switch CommandLine.arguments[1].lowercased() {
case "g": keyCode = CGKeyCode(kVK_ANSI_G)
case "h": keyCode = CGKeyCode(kVK_ANSI_H)
case "l": keyCode = CGKeyCode(kVK_ANSI_L)
case "y": keyCode = CGKeyCode(kVK_ANSI_Y)
default:
    exit(1)
}

// Wait briefly so Squirrel finishes clearing marked text / closing candidate box
usleep(20_000)

let source = CGEventSource(stateID: .hidSystemState)
if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
   let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
    keyDown.flags = .maskControl
    keyUp.flags = .maskControl
    keyDown.post(tap: .cgSessionEventTap)
    usleep(1_000)
    keyUp.post(tap: .cgSessionEventTap)
}
