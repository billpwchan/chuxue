// Composes Resources/AppIcon.icns from layers the app renders with its own shaders:
//   CHUXUE_ICON_OUT=build/icon .build/release/Chuxue && swift scripts/icon.swift
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func grad(_ c: [CGColor], _ l: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: c as CFArray, locations: l)! }
func load(_ p: String) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}

let man = load("build/icon/man.png"), front = load("build/icon/front.png"), glow = load("build/icon/glow.png")

func master() -> CGImage {
    let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let full = CGRect(x: 0, y: 0, width: S, height: S)
    // Apple's icon grid: an 824 pt body centred on the 1024 canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0x000000, 0.32))
    ctx.addPath(squircle); ctx.setFillColor(rgb(0x18223f)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()
    // dusk: deep at the top, lifting toward the horizon (CG is y-up here)
    ctx.drawLinearGradient(grad([rgb(0x0f1730), rgb(0x23366a), rgb(0x4e6aa3)], [0, 0.6, 1]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 180), options: [])
    ctx.drawRadialGradient(grad([rgb(0xffd6a0, 0.20), rgb(0xffd6a0, 0)], [0, 1]),
                           startCenter: CGPoint(x: 512, y: 230), startRadius: 0, endCenter: CGPoint(x: 512, y: 230), endRadius: 460, options: [])

    // snowfall at three depths: soft and large near, crisp and small far
    var seed: UInt64 = 0x2545f4914f6cdd1d
    func rnd() -> CGFloat { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return CGFloat(seed % 100000) / 100000 }
    for layer in 0..<3 {
        let count = [34, 18, 6][layer]
        for _ in 0..<count {
            let x = 110 + rnd() * 804, y = 260 + rnd() * 660
            let r: CGFloat = [2.2, 4.0, 9.0][layer] * (0.7 + rnd() * 0.6)
            let a: CGFloat = [0.55, 0.8, 0.35][layer] * (0.6 + rnd() * 0.4)
            if layer == 2 {
                ctx.drawRadialGradient(grad([rgb(0xffffff, a), rgb(0xffffff, 0)], [0.2, 1]), startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                       endCenter: CGPoint(x: x, y: y), endRadius: r * 1.6, options: [])
            } else {
                ctx.setFillColor(rgb(0xffffff, a)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
    }

    ctx.draw(man, in: full)
    // where the drift swallows the body, the body is in shade
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 212); ctx.scaleBy(x: 1, y: 0.28)
    ctx.drawRadialGradient(grad([rgb(0x1b2b58, 0.42), rgb(0x1b2b58, 0)], [0, 1]), startCenter: .zero, startRadius: 0,
                           endCenter: .zero, endRadius: 170, options: [])
    ctx.restoreGState()
    ctx.draw(front, in: full)
    ctx.setBlendMode(.plusLighter)
    ctx.draw(glow, in: full)
    ctx.setBlendMode(.normal)
    ctx.restoreGState()

    ctx.addPath(squircle); ctx.setStrokeColor(rgb(0xffffff, 0.09)); ctx.setLineWidth(2.5); ctx.strokePath()
    return ctx.makeImage()!
}

func png(_ img: CGImage, px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: px, height: px))
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let m = master()
let set = URL(fileURLWithPath: "build/AppIcon.iconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! png(m, px: px).write(to: set.appendingPathComponent("icon_\(name).png"))
}
print(set.path)
