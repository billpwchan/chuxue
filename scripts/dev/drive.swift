import Cocoa
// usage: drive move x y | drag x1 y1 x2 y2 ms | optclick x y | click x y | hover x y secs
let a = CommandLine.arguments
func post(_ t: CGEventType, _ p: CGPoint, flags: CGEventFlags = []) {
  let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
  e.flags = flags; e.post(tap: .cghidEventTap)
}
func sleepMs(_ ms: Double) { usleep(useconds_t(ms * 1000)) }
let cmd = a[1]
let n = a.dropFirst(2).compactMap { Double($0) }
switch cmd {
case "move": post(.mouseMoved, CGPoint(x: n[0], y: n[1]))
case "hover":
  let end = Date().addingTimeInterval(n[2]); var k = 0.0
  while Date() < end { post(.mouseMoved, CGPoint(x: n[0] + sin(k) * 0.5, y: n[1])); k += 1; sleepMs(50) }
case "click":
  let p = CGPoint(x: n[0], y: n[1]); post(.mouseMoved, p); sleepMs(80); post(.leftMouseDown, p); sleepMs(60); post(.leftMouseUp, p)
case "optclick":
  let p = CGPoint(x: n[0], y: n[1])
  let src = CGEventSource(stateID: .hidSystemState)
  let kd = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: true)!; kd.type = .flagsChanged; kd.flags = .maskAlternate; kd.post(tap: .cghidEventTap)
  post(.mouseMoved, p, flags: .maskAlternate); sleepMs(260)
  post(.leftMouseDown, p, flags: .maskAlternate); sleepMs(50); post(.leftMouseUp, p, flags: .maskAlternate); sleepMs(120)
  let ku = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: false)!; ku.type = .flagsChanged; ku.flags = []; ku.post(tap: .cghidEventTap)
case "drag":
  let p1 = CGPoint(x: n[0], y: n[1]), p2 = CGPoint(x: n[2], y: n[3]); let ms = n.count > 4 ? n[4] : 600
  post(.mouseMoved, p1); sleepMs(150); post(.leftMouseDown, p1); sleepMs(80)
  let steps = Int(ms / 16)
  for i in 1...steps { let t = Double(i) / Double(steps); let e = t * t
    post(.leftMouseDragged, CGPoint(x: p1.x + (p2.x - p1.x) * e, y: p1.y + (p2.y - p1.y) * e)); sleepMs(16) }
  post(.leftMouseUp, p2)
default: break
}
