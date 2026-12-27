// optclick X Y [HOLD ms]: the Option key goes down, one click, the key goes up
import Cocoa
let a = CommandLine.arguments, p = CGPoint(x: Double(a[1])!, y: Double(a[2])!), s = CGEventSource(stateID: .hidSystemState)
func key(_ d: Bool) { let e = CGEvent(keyboardEventSource: s, virtualKey: 58, keyDown: d)!; e.type = .flagsChanged; e.flags = d ? .maskAlternate : []; e.post(tap: .cghidEventTap); usleep(120000) }
func m(_ t: CGEventType) { let e = CGEvent(mouseEventSource: s, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!; e.flags = .maskAlternate; e.setIntegerValueField(.mouseEventClickState, value: 1); e.post(tap: .cghidEventTap); usleep(60000) }
key(true); if a.count > 3 { usleep(UInt32(a[3])! * 1000) }; m(.leftMouseDown); m(.leftMouseUp); usleep(150000); key(false)
