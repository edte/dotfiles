import CoreGraphics

let source = CGEventSource(stateID: .hidSystemState)
let keyCode: CGKeyCode = 0x33 // delete_or_backspace

if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
   let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
    keyDown.flags = .maskAlternate
    keyUp.flags = .maskAlternate
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)
}
