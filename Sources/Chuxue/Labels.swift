import AppKit
import CoreText
import Metal

/// Text drawn into the scene: a lion's scroll, a cheer, a wish on a tanzaku. Strings are set
/// with CoreText once, packed into one texture, and drawn as tinted quads.
struct LabelSpec: Hashable {
    var text: String
    /// PostScript names, first that is installed wins; the system font is the last resort.
    var fonts: [String]
    var size: CGFloat
    var vertical = false

    static func calligraphy(_ text: String, size: CGFloat, vertical: Bool = false) -> LabelSpec {
        LabelSpec(text: text, fonts: ["STKaitiTC-Bold", "STKaitiSC-Bold", "STKaiti", "STSongti-TC-Bold", "STSongti-SC-Bold"], size: size, vertical: vertical)
    }
    static func serif(_ text: String, size: CGFloat) -> LabelSpec {
        LabelSpec(text: text, fonts: ["Baskerville-Italic", "Georgia-Italic", "Times-Italic"], size: size)
    }
    static func rounded(_ text: String, size: CGFloat) -> LabelSpec {
        let cjk: [String] = switch Lang.current {
        case .hans: ["STYuanti-SC-Bold"]
        case .hant: ["STYuanti-TC-Bold"]
        case .en: []
        }
        return LabelSpec(text: text, fonts: cjk + ["HiraMaruProN-W6", "HiraMaruProN-W4"], size: size)
    }
}

/// One label placed in the world: centred at `center`, `height` points tall (width follows the
/// text), rotated, tinted; `reveal` shows only the top part (a scroll unrolling).
struct LabelDraw {
    var spec: LabelSpec
    var center: V2
    var height: Float
    var rot: Float = 0
    var tint: V4
    var reveal: Float = 1
    /// Belongs to the sky: hidden behind windows and the Dock.
    var sky = false
}

struct LabelGPU { var a: V4; var b: V4; var c: V4; var d: V4 }

final class LabelAtlas {
    let texture: MTLTexture
    private var entries: [LabelSpec: (uv: V4, aspect: Float)] = [:]
    private var x = 2, y = 2, rowH = 0
    private let W = 2048, H = 2048
    private let scale: CGFloat = 3

    init?(device: MTLDevice) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false)
        d.usage = [.shaderRead]
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        texture = t
    }

    private static func font(_ spec: LabelSpec) -> CTFont {
        for name in spec.fonts {
            let f = CTFontCreateWithName(name as CFString, spec.size, nil)
            if (CTFontCopyPostScriptName(f) as String) == name { return f }
        }
        return CTFontCreateUIFontForLanguage(.system, spec.size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, spec.size, nil)
    }

    private static var measured: [LabelSpec: Float] = [:]

    /// Width over height of a horizontal label as the atlas will draw it, for laying things out beside it.
    static func aspect(_ spec: LabelSpec) -> Float {
        if let a = measured[spec] { return a }
        let font = LabelAtlas.font(spec)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: spec.text, attributes: [.font: font]))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading)) + spec.size * 0.1
        let a = Float(w / (ascent + descent + spec.size * 0.1))
        measured[spec] = a
        return a
    }

    func entry(_ spec: LabelSpec) -> (uv: V4, aspect: Float)? {
        if let e = entries[spec] { return e }
        let font = LabelAtlas.font(spec)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let glyphs: [String] = spec.vertical ? spec.text.map { String($0) } : [spec.text]
        let lines = glyphs.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attrs)) }
        var widths: [CGFloat] = []
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        for l in lines { widths.append(CGFloat(CTLineGetTypographicBounds(l, &ascent, &descent, &leading))) }
        let lineH = ascent + descent
        let step = spec.vertical ? spec.size * 1.08 : lineH
        let wPt = (widths.max() ?? 0) + spec.size * 0.1
        let hPt = spec.vertical ? step * CGFloat(lines.count) : lineH + spec.size * 0.1
        let pw = Int(ceil(wPt * scale)) + 4, ph = Int(ceil(hPt * scale)) + 4
        guard pw < W - 4, ph < H - 4 else { return nil }
        if x + pw > W - 2 { x = 2; y += rowH + 2; rowH = 0 }
        guard y + ph < H - 2 else { return nil }
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(false)
        let topPt = CGFloat(ph) / scale - 2 / scale
        for (i, l) in lines.enumerated() {
            let lx = (CGFloat(pw) / scale - widths[i]) / 2
            let baseline = topPt - CGFloat(i) * step - ascent - (spec.vertical ? (step - lineH) / 2 : spec.size * 0.05)
            ctx.textPosition = CGPoint(x: lx, y: baseline)
            CTLineDraw(l, ctx)
        }
        guard let data = ctx.data else { return nil }
        texture.replace(region: MTLRegionMake2D(x, y, pw, ph), mipmapLevel: 0, withBytes: data, bytesPerRow: pw * 4)
        let uv = V4(Float(x) / Float(W), Float(y) / Float(H), Float(x + pw) / Float(W), Float(y + ph) / Float(H))
        let e = (uv, Float(pw) / Float(ph))
        entries[spec] = e
        x += pw + 2
        rowH = max(rowH, ph)
        return e
    }

    func instances(_ draws: [LabelDraw]) -> [LabelGPU] {
        draws.compactMap { d in
            guard let e = entry(d.spec) else { return nil }
            let h = d.height * d.reveal
            let w = d.height * e.aspect
            let uv = V4(e.uv.x, e.uv.y, e.uv.z, e.uv.y + (e.uv.w - e.uv.y) * d.reveal)
            // Centre the revealed part where its full-height self would have its top.
            let c = d.center + V2(-sin(d.rot), cos(d.rot)) * (h - d.height) * 0.5
            return LabelGPU(a: V4(c.x, c.y, w, h), b: uv, c: d.tint, d: V4(d.rot, d.sky ? 1 : 0, 0, 0))
        }
    }
}

let labelShaderSource = #"""
struct Label { float4 a; float4 b; float4 c; float4 d; };
struct LabOut { float4 pos [[position]]; float2 uv; float2 world; float4 tint [[flat]]; float sky [[flat]]; };

vertex LabOut labelV(uint vid [[vertex_id]], uint iid [[instance_id]], device const Label* L [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Label l = L[iid];
    float2 t = quadV[vid] * 0.5 + 0.5;
    float2 off = (t - 0.5) * l.a.zw;
    float r = l.d.x;
    float2 ro = float2(off.x * cos(r) - off.y * sin(r), off.x * sin(r) + off.y * cos(r));
    LabOut o;
    o.world = l.a.xy + ro;
    o.pos = float4(toNDC(o.world, u), 0, 1);
    o.uv = mix(l.b.xy, l.b.zw, t);
    o.tint = l.c;
    o.sky = l.d.y;
    return o;
}

fragment float4 labelF(LabOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant U& u [[buffer(1)]],
                       device const float4* occ [[buffer(2)]]) {
    if (in.sky > 0.5 && occluded(in.world, occ, u.occN)) discard_fragment();
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float a = tex.sample(s, in.uv).a;
    return float4(in.tint.rgb * a, a) * in.tint.a;
}
"""#
