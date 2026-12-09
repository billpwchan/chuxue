// Draws the disk image window's background: swift scripts/dmg/background.swift <wallpaper.png> <out dir>
// The wallpaper is the README's (Unsplash FFZ7-omOr18, moon painted out). Writes background.png and
// background@2x.png, 640 × 448 pt: the bottom 28 pt is spare snow, in case Finder counts the title bar
// in the window height. Icons sit at (170, 196) and (470, 196).
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let wall = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write("usage: background.swift <wallpaper> <out dir>\n".data(using: .utf8)!); exit(1)
}
let W: CGFloat = 640, H: CGFloat = 448

func render(scale: CGFloat, simulateLabels: NSColor? = nil) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Flip so y runs down, like Finder's icon coordinates.
    ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

    // The night valley: the peaks under the icons, the lit lodges along the bottom.
    let ws = wall.size
    let drawH = H * 1.08, drawW = drawH * ws.width / ws.height
    wall.draw(in: NSRect(x: (W - drawW) / 2 - 18, y: H - drawH + 6, width: drawW, height: drawH),
              from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    NSColor(calibratedRed: 0.02, green: 0.04, blue: 0.12, alpha: 0.30).setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill(using: .sourceAtop)
    let top = NSGradient(colors: [NSColor(calibratedRed: 0.01, green: 0.02, blue: 0.08, alpha: 0.72), .clear])!
    top.draw(in: NSRect(x: 0, y: 0, width: W, height: 130), angle: 90)
    // A snow bank the icons stand on, like the pile on the Dock. Its middle tone keeps Finder's
    // labels legible in both appearances: black in light mode, white in dark mode.
    let bank = NSBezierPath()
    bank.move(to: NSPoint(x: 0, y: 252))
    bank.curve(to: NSPoint(x: 210, y: 247), controlPoint1: NSPoint(x: 70, y: 243), controlPoint2: NSPoint(x: 140, y: 245))
    bank.curve(to: NSPoint(x: 430, y: 249), controlPoint1: NSPoint(x: 290, y: 250), controlPoint2: NSPoint(x: 360, y: 253))
    bank.curve(to: NSPoint(x: W, y: 244), controlPoint1: NSPoint(x: 520, y: 245), controlPoint2: NSPoint(x: 590, y: 241))
    bank.line(to: NSPoint(x: W, y: H)); bank.line(to: NSPoint(x: 0, y: H)); bank.close()
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = NSColor(white: 0, alpha: 0.45); shadow.shadowBlurRadius = 14; shadow.shadowOffset = NSSize(width: 0, height: 4)
    shadow.set()
    NSGradient(colors: [NSColor(calibratedRed: 0.62, green: 0.69, blue: 0.84, alpha: 1),
                        NSColor(calibratedRed: 0.53, green: 0.60, blue: 0.76, alpha: 1),
                        NSColor(calibratedRed: 0.50, green: 0.57, blue: 0.73, alpha: 1)],
               atLocations: [0, 0.18, 1], colorSpace: .deviceRGB)!.draw(in: bank, angle: 90)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    bank.addClip()
    let lip = NSBezierPath(); lip.append(bank); lip.lineWidth = 2.2
    NSColor(white: 1, alpha: 0.55).setStroke(); lip.stroke()
    // Packed-snow grain, so the bank isn't a flat fill.
    var g: UInt64 = 0xb1a5
    func grain() -> CGFloat { g = g &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(g >> 33) / CGFloat(1 << 31) }
    for _ in 0..<5200 {
        let x = grain() * W, y = 244 + grain() * (H - 244), r = 0.35 + grain() * 0.7
        NSColor(white: grain() < 0.5 ? 1 : 0.2, alpha: 0.05 + grain() * 0.07).setFill()
        NSBezierPath(ovalIn: NSRect(x: x, y: y, width: r, height: r)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Snow, as the app draws it: soft round flakes in three depths.
    var seed: UInt64 = 0x5eed
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    for layer in 0..<3 {
        let n = [70, 34, 12][layer], r: ClosedRange<CGFloat> = [0.6...1.1, 1.2...1.9, 2.2...3.2][layer]
        for _ in 0..<n {
            let p = NSPoint(x: rnd() * W, y: rnd() * H), rad = r.lowerBound + rnd() * (r.upperBound - r.lowerBound)
            let a = [0.45, 0.65, 0.85][layer] * (0.6 + 0.4 * rnd())
            let g = NSGradient(colors: [NSColor(white: 1, alpha: a), NSColor(white: 1, alpha: 0)])!
            g.draw(fromCenter: p, radius: 0, toCenter: p, radius: rad * 1.6, options: [])
        }
    }

    // The arrow between the app and Applications.
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 252, y: 196)); arrow.line(to: NSPoint(x: 388, y: 196))
    arrow.move(to: NSPoint(x: 377, y: 188)); arrow.line(to: NSPoint(x: 389, y: 196)); arrow.line(to: NSPoint(x: 377, y: 204))
    arrow.lineWidth = 1.6; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    NSColor(white: 1, alpha: 0.7).setStroke(); arrow.stroke()

    // Light type on the night sky; ink on the snow.
    func text(_ s: String, _ font: NSFont, _ alpha: CGFloat, y: CGFloat, kern: CGFloat = 0, ink: Bool = false) {
        let shadow = NSShadow(); shadow.shadowColor = NSColor(white: ink ? 1 : 0, alpha: ink ? 0.18 : 0.5); shadow.shadowBlurRadius = ink ? 2 : 6
        let para = NSMutableParagraphStyle(); para.alignment = .center
        let color = ink ? NSColor(calibratedRed: 0.04, green: 0.07, blue: 0.16, alpha: alpha) : NSColor(white: 1, alpha: alpha)
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color,
                                                .paragraphStyle: para, .shadow: shadow, .kern: kern]
        NSAttributedString(string: s, attributes: a).draw(in: NSRect(x: 20, y: y, width: W - 40, height: 40))
    }
    let zh = { (size: CGFloat, w: NSFont.Weight) in
        NSFont(name: w == .semibold ? "PingFangSC-Semibold" : w == .medium ? "PingFangSC-Medium" : "PingFangSC-Regular", size: size)!
    }
    text("把初雪拖进「应用程序」", zh(21, .semibold), 1, y: 42, kern: 1)
    text("Drag Chuxue into Applications", .systemFont(ofSize: 12.5, weight: .regular), 0.72, y: 74)
    text("第一次打开如果被拦下：点「完成」，再到 系统设置 › 隐私与安全性，点「仍要打开」", zh(12.5, .medium), 0.88, y: 350, ink: true)
    text("Blocked on first open?  Click Done, then System Settings › Privacy & Security › Open Anyway", .systemFont(ofSize: 10.5, weight: .medium), 0.62, y: 373, ink: true)

    if let c = simulateLabels {
        for (x, s) in [(170.0, "Chuxue"), (470.0, "Applications")] {
            let para = NSMutableParagraphStyle(); para.alignment = .center
            NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: c, .paragraphStyle: para])
                .draw(in: NSRect(x: x - 60, y: 196 + 64 + 2, width: 120, height: 20))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let out = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
try render(scale: 1).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("background.png"))
try render(scale: 2).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("background@2x.png"))
if ProcessInfo.processInfo.environment["DMG_LABEL_CHECK"] != nil {
    try render(scale: 2, simulateLabels: .black).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("check-light.png"))
    try render(scale: 2, simulateLabels: .white).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("check-dark.png"))
}
