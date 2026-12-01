import Cocoa
// testwin x y w h moveAt dx dy quitAt   (CG top-left coords for x,y)
let a = CommandLine.arguments.dropFirst().compactMap { Double($0) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let H = NSScreen.screens[0].frame.height
let w = NSWindow(contentRect: NSRect(x: a[0], y: H - a[1] - a[3], width: a[2], height: a[3]), styleMask: [.titled, .closable], backing: .buffered, defer: false)
w.title = "初雪测试"
w.backgroundColor = NSColor(white: 0.96, alpha: 1)
w.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + a[4]) {
  let start = w.frame.origin; var k = 0
  Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { t in
    k += 1; let u = min(Double(k) / 14, 1); let e = 1 - pow(1 - u, 3)
    w.setFrameOrigin(NSPoint(x: start.x + a[5] * e, y: start.y - a[6] * e))
    if u >= 1 { t.invalidate() }
  }
}
DispatchQueue.main.asyncAfter(deadline: .now() + a[7]) { exit(0) }
app.run()
