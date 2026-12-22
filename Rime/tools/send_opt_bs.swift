import CoreGraphics
import Darwin

// Wait briefly so Squirrel finishes clearing marked text / closing candidate box
usleep(20_000)

let source = CGEventSource(stateID: .hidSystemState)
let keyCode: CGKeyCode = 0x33 // delete_or_backspace

if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
   let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
    keyDown.flags = .maskAlternate
    keyUp.flags = .maskAlternate
    keyDown.post(tap: .cgSessionEventTap)
    usleep(1_000)
    keyUp.post(tap: .cgSessionEventTap)
}
