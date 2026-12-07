import Foundation
import simd

/// Lunar New Year through the Lantern Festival: red lanterns hung along the top of the sky, a
/// string of firecrackers going off now and then, more on ⌥-click, and on ⌥-hold the 青 (a lettuce
/// tied with a red packet) for a lion on the Dock to snatch. On the last nights (元宵) sky lanterns rise.
final class NewYear {
    struct Hanging { var x: Float; var top: Float; var len: Float; var style: Int; var ang: Float = 0; var av: Float = 0; var seed: Float; var r: Float }
    struct SkyLantern { var p: V2; var t: Float = 0; var life: Float; var r: Float; var seed: Float; var rise: Float }
    struct Cracker { var top: V2; var n: Int; var t: Float = 0; var popped = 0; var dur: Float }
    struct Flash { var p: V2; var t: Float = 0 }
    struct Qing { var ball: V2; var v: V2 = .zero; var eaten = false; var gone = false }

    unowned let world: World
    var active = false
    var lanternNight = false
    private(set) var hangs: [Hanging] = []
    private(set) var sky: [SkyLantern] = []
    private(set) var crackers: [Cracker] = []
    private(set) var flashes: [Flash] = []
    private(set) var qing: Qing?
    private var nextSky: Float = 0
    private var nextString: Float = 10
    private var layoutKey = ""
    private var clock: Float = 0

    init(world: World) { self.world = world }

    func reset() { hangs.removeAll(); sky.removeAll(); crackers.removeAll(); flashes.removeAll(); qing = nil; layoutKey = ""; nextString = clock + 10 }

    // MARK: Update

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        guard active else { if !hangs.isEmpty { reset() }; return }
        layout()
        // Lanterns swing as pendulums in the gusting wind.
        let wind = world.wind
        for i in hangs.indices {
            var h = hangs[i]
            let L = max(h.len + h.r, 20)
            let push = (wind * 0.004 + noise1(clock * 0.35 + h.seed * 9) * 0.06) * (30 / L)
            h.av += (-9.8 * 60 / L * sin(h.ang) + push * 40 - h.av * 1.1) * dt
            h.ang += h.av * dt
            hangs[i] = h
        }
        if lanternNight {
            nextSky -= dt
            if nextSky <= 0, sky.count < 26, let s = world.desk.screens.first {
                nextSky = rng.r(1.2, 3.2)
                let r = rng.r(5, 15)
                sky.append(SkyLantern(p: V2(Float(s.minX) + Float(s.width) * rng.r(0.04, 0.96), Float(s.maxY) + 20), life: rng.r(26, 40),
                                      r: r, seed: rng.f(), rise: 6 + r * 1.3))
            }
        }
        for i in sky.indices {
            sky[i].t += dt
            sky[i].p += V2(wind * 0.12 + sin(sky[i].t * 0.4 + sky[i].seed * 20) * 3, -sky[i].rise) * dt
        }
        sky.removeAll { $0.t > $0.life || $0.p.y < world.minY - 40 }

        for i in crackers.indices {
            crackers[i].t += dt
            let c = crackers[i]
            let due = Int(min(c.t / c.dur, 1) * Float(c.n))
            if due > c.popped {
                for k in c.popped..<due { pop(c, k) }
                crackers[i].popped = due
            }
        }
        crackers.removeAll { $0.popped >= $0.n && $0.t > $0.dur + 0.3 }
        if clock > nextString {
            nextString = clock + rng.r(45, 90)
            hangString()
        }
        for i in flashes.indices { flashes[i].t += dt }
        flashes.removeAll { $0.t > 0.35 }

        updateQing(dt, pointer: pointer, held: held)
    }

    /// Lanterns hang from the bottom of the menu bar, a little apart, in pairs of lengths.
    private func layout() {
        let key = world.desk.screens.map { "\($0)" }.joined()
        guard key != layoutKey else { return }
        layoutKey = key
        hangs.removeAll()
        for (i, s) in world.desk.screens.enumerated() {
            let top = i < world.desk.menuBarBottom.count ? Float(world.desk.menuBarBottom[i]) : Float(s.minY) + 25
            var x = Float(s.minX) + rng.r(60, 120)
            var k = 0
            while x < Float(s.maxX) - 50 {
                let style = k % 5 == 2 ? 1 : 0
                let r: Float = style == 1 ? rng.r(11, 13) : rng.r(15, 21)
                let len: Float = (k % 2 == 0 ? rng.r(16, 34) : rng.r(52, 86))
                hangs.append(Hanging(x: x, top: top, len: len, style: style, ang: rng.r(-0.05, 0.05), seed: rng.f(), r: r))
                x += rng.r(150, 210)
                k += 1
            }
        }
    }

    // MARK: Firecrackers

    /// ⌥-click: a string of firecrackers hung at the pointer, going off from the bottom up.
    func firecrackers(at p: V2) {
        let n = Int(rng.r(14, 22))
        crackers.append(Cracker(top: p, n: n, dur: Float(n) * 0.075))
        world.sound?.crackle(x: p.x, n: n)
        world.cast.startle(at: p)
    }

    /// Now and then a string goes off under the eaves of the front window, as from a doorway on the
    /// street; with no window, under a lantern.
    private func hangString() {
        if let w = world.desk.windows.first(where: { $0.rect.width > 240 && Float($0.rect.minY) > world.minY + 60 }) {
            let inset = CGFloat(rng.r(28, 64))
            let x = rng.chance(0.5) ? w.rect.minX + inset : w.rect.maxX - inset
            firecrackers(at: V2(Float(x), Float(w.rect.minY) + 1))
        } else if let h = hangs.randomElement(using: &rng) {
            let radY = h.style == 1 ? h.r * 1.3 : h.r * 0.84
            firecrackers(at: V2(h.x, h.top) + V2(sin(h.ang), cos(h.ang)) * (h.len + h.r * 0.2 + radY * 2 + h.r * 1.1))
        }
    }

    static func crackerY(_ c: Cracker, _ k: Int) -> Float { c.top.y + 8 + Float(c.n - 1 - k) * 3.4 }

    private func pop(_ c: Cracker, _ k: Int) {
        let p = V2(c.top.x + (k % 2 == 0 ? -2.4 : 2.4), NewYear.crackerY(c, k))
        flashes.append(Flash(p: p + V2(rng.r(-3, 3), rng.r(-3, 3))))
        for _ in 0..<Int(rng.r(4, 8)) {
            let a = rng.r(0, 6.283)
            let sp = rng.r(40, 150)
            world.scatter(p, v: V2(cos(a) * sp, sin(a) * sp * 0.7 - 70), kind: 3, size: rng.r(2.8, 4.4))
        }
        world.spawnSmoke(p, r: rng.r(5, 9))
    }

    // MARK: The 青 in your hand

    private func updateQing(_ dt: Float, pointer: V2, held: Bool) {
        if !held { if qing != nil { qing = nil }; return }
        if qing == nil { qing = Qing(ball: pointer + V2(0, 40)) }
        guard var q = qing, !q.eaten else { return }
        let anchor = pointer + V2(0, 4)
        let rest: Float = 38
        q.v += V2(0, 300) * dt
        q.v *= max(0, 1 - dt * 1.6)
        q.ball += q.v * dt
        let d = q.ball - anchor
        let len = simd_length(d)
        if len > rest {
            let n = d / len
            q.ball = anchor + n * rest
            let out = simd_dot(q.v, n)
            if out > 0 { q.v -= n * out }
        }
        qing = q
    }

    /// A lion's mouth closed on the 青.
    func eatQing() { qing?.eaten = true }

    // MARK: Emit

    func emit(sky back: inout [SpriteGPU], front: inout [SpriteGPU], glass: inout [SpriteGPU], pointer: V2, fade: Float) {
        guard active else { return }
        let t = Float(world.time)
        // A festival of lanterns is a night: a warm dark behind them, deeper on 元宵 when the sky lanterns go up.
        world.skyVeil(&back, alpha: (lanternNight ? 0.84 : 0.66) * fade, zenith: V3(0.03, 0.014, 0.02), warmth: 1)
        for h in hangs {
            let flicker = 0.92 + 0.08 * noise1(t * 3 + h.seed * 30)
            back.append(SpriteGPU(a: V4(h.x, h.top, h.r, fade), b: V4(SK.lantern.rawValue, h.ang, h.seed, h.len),
                                  c: V4(Float(h.style), flicker, lanternNight ? 1 : 0, 0)))
            // 福 in gold on the belly, swinging with it.
            let radY = h.style == 1 ? h.r * 1.3 : h.r * 0.84
            let down = h.len + h.r * 0.2 + radY
            let c = V2(h.x, h.top) + V2(sin(h.ang), cos(h.ang)) * down
            let size = (h.style == 1 ? h.r * 1.25 : h.r * 1.2)
            world.gLabels.append(LabelDraw(spec: .calligraphy("福", size: 40), center: c, height: size, rot: -h.ang,
                                           tint: V4(0.2, 0.02, 0.02, 0.8 * fade), sky: true))
        }
        for l in sky {
            let a = min(l.t / 2, 1) * min((l.life - l.t) / 4, 1) * fade
            let depth = (l.r - 5) / 10
            back.append(SpriteGPU(a: V4(l.p.x, l.p.y, l.r, a * (0.55 + 0.45 * depth)), b: V4(SK.skyLantern.rawValue, sin(l.t * 0.7 + l.seed * 9) * 0.08, l.seed, 0),
                                  c: V4(0.92 + 0.08 * noise1(t * 6 + l.seed * 40), 0, 0, 0)))
        }
        for c in crackers {
            let left = c.n - c.popped
            if left > 0 {
                front.append(SpriteGPU(a: V4(c.top.x, c.top.y, 0, fade), b: V4(SK.cracker.rawValue, 0, Float(c.n), Float(left)), c: .zero))
            }
        }
        for f in flashes {
            let k = 1 - f.t / 0.35
            front.append(sprite(.glow, f.p, r: 22 * (0.6 + 0.4 * k), a: k * k * fade, w: 1, c: V4(1, 0.8, 0.5, 1)))
            front.append(sprite(.glow, f.p, r: 6, a: k * fade, w: 1, c: V4(1, 0.97, 0.9, 1)))
        }
        if let q = qing, !q.eaten {
            let sway = atan2(q.ball.x - pointer.x, q.ball.y - pointer.y)
            glass.append(SpriteGPU(a: V4(pointer.x, pointer.y + 4, 0.5, fade), b: V4(SK.wire.rawValue, 0.5, 0.1, 0.1),
                                   c: V4(q.ball.x, q.ball.y - 12, 0, 0)))
            glass.append(SpriteGPU(a: V4(q.ball.x, q.ball.y, 12, fade), b: V4(SK.qing.rawValue, -sway, 0, 0), c: .zero))
        }
    }

    /// Light from the lanterns and firecracker flashes, for figures nearby.
    func light(at q: V2) -> V3 {
        var acc = V3(0, 0, 0)
        for f in flashes {
            let k = 1 - f.t / 0.35
            let d = simd_distance(f.p, q) / 90
            acc += V3(1, 0.7, 0.4) * (k * k * 0.9 / (1 + d * d * 3))
        }
        return acc
    }
}

/// Sprites for the festivals: hanging lanterns (11), sky lanterns (12), a string of firecrackers (13),
/// the 青 (14). Vertex and fragment entry points are forward-declared in the main shader.
let festiveShaderSource = #"""

float2 festiveRot(float2 l, float a) { return float2(l.x * cos(a) + l.y * sin(a), -l.x * sin(a) + l.y * cos(a)); }

SpOut festiveV(Sprite s, uint vid, constant U& u) {
    SpOut o;
    o.a = s.a; o.b = s.b; o.c = s.c;
    int k = int(s.b.x + 0.5);
    float R = s.a.z;
    float2 lo, hi;
    if (k == 11) { lo = float2(-R * 1.9, -2.0); hi = float2(R * 1.9, s.b.w + R * 3.2); }
    else if (k == 12) { lo = float2(-R * 2.6); hi = float2(R * 2.6); }
    else if (k == 13) { lo = float2(-9.0, -3.0); hi = float2(9.0, 12.0 + s.b.z * 3.4); }
    else if (k == 15) { lo = float2(-R * 0.5 - 4.0, -4.0); hi = float2(R * 0.5 + 4.0, s.b.w * s.b.z + 5.0); }
    else if (k == 16) { lo = float2(-R * 3.2); hi = float2(R * 3.2); }
    else if (k == 17) { lo = float2(-R * 1.5, -R * 2.0); hi = float2(R * 1.8, R * 1.1); }
    else if (k == 18) { lo = float2(-R * 1.4, -R * 2.9); hi = float2(R * 1.9, 1.0); }
    else if (k == 19) { lo = float2(-R * 1.3); hi = float2(R * 1.3); }
    else if (k == 20) { lo = float2(-6.0, -8.0) * R; hi = float2(48.0, 22.0) * R; }
    else if (k == 21) { lo = float2(-R * 1.4 - 1.0, -R * 2.0 - 1.0); hi = float2(R * 1.4 + 1.0, R * 1.7 + 1.0); }
    else if (k == 22) { lo = float2(-R * 1.6, -2.0); hi = float2(R * 1.6, s.b.w + R * 4.2); }
    else if (k == 23) { lo = float2(-46.0, -72.0); hi = float2(46.0, 6.0); }
    else if (k == 24) { lo = float2(-R * 1.2 - 1.0, -R * 1.6 - 1.0); hi = float2(R * 1.2 + 1.0, R * 1.4 + 1.0); }
    else if (k == 25) { lo = float2(-19.0, -82.0); hi = float2(25.0, 3.0); }
    else if (k == 26) { lo = float2(-R * 1.25, -R * 2.25); hi = float2(R * 1.25, R * 0.3); }
    else if (k == 27) { lo = float2(-R * 3.1, -R * 2.5); hi = float2(R * 3.1, R * 2.5); }
    else if (k == 28) { lo = -s.c.xy * 0.5; hi = s.c.xy * 0.5; }
    else if (k == 29) { lo = float2(-90.0, -214.0); hi = float2(90.0, 4.0); }
    else if (k == 30) { lo = float2(-8.0, -1.0); hi = float2(8.0, R + 6.0); }
    else { lo = float2(-R * 1.7, -R - 13.0); hi = float2(R * 1.7, R + 4.0); }
    float2 l = mix(lo, hi, quadV[vid] * 0.5 + 0.5);
    float ang = (k == 11 || k == 12 || k == 14 || k == 15 || k == 17 || k == 19 || k == 20 || k == 22 || k == 23 || k == 24 || k == 25 || k == 27 || k == 28 || k == 29 || k == 30) ? s.b.y : 0.0;
    o.local = l;
    o.pos = float4(toNDC(s.a.xy + festiveRot(l, ang), u), 0, 1);
    return o;
}

float2 festiveWorld(SpOut in) {
    int k = int(in.b.x + 0.5);
    float ang = (k == 11 || k == 12 || k == 14 || k == 15 || k == 17 || k == 19 || k == 20 || k == 22 || k == 23 || k == 24 || k == 25 || k == 27 || k == 28 || k == 29 || k == 30) ? in.b.y : 0.0;
    return in.a.xy + festiveRot(in.local, ang);
}

float4 lanternF(SpOut in, float aa, float time) {
    float2 p = in.local;
    float R = in.a.z, len = in.b.w, seed = in.b.z;
    int style = int(in.c.x + 0.5);
    float flick = in.c.y;
    float4 acc = float4(0);
    float3 gold = float3(0.96, 0.74, 0.3);
    float2 rad = style == 1 ? float2(R * 0.72, R * 1.3) : float2(R * 1.0, R * 0.84);
    float capH = R * 0.2;
    float2 bc = float2(0, len + capH + rad.y);
    float2 q = (p - bc) / rad;
    float body = (length(q) - 1.0) * min(rad.x, rad.y);
    // Warm glow around the lantern, under everything
    float2 gq = (p - bc) / (rad * 1.5);
    float g = exp(-dot(gq, gq) * 1.6) * 0.34 * flick;
    acc = float4(float3(1.0, 0.36, 0.12) * g, g * 0.55);
    // String
    over(acc, float3(0.4, 0.06, 0.05), cover(abs(p.x) - 0.38, aa) * step(p.y, len + 0.5) * step(-1.0, p.y));
    // Body, lit from within
    if (body < aa * 2.0) {
        float r2 = saturate(dot(q, q));
        float lon = q.x / sqrt(max(1.0 - q.y * q.y, 0.05));
        float ribs = abs(fract(lon * (style == 1 ? 3.5 : 3.0) + 0.5) - 0.5);
        float inner = (1.0 - r2) * flick;
        float3 col = mix(float3(0.5, 0.02, 0.03), float3(1.0, 0.36, 0.14), smoothstep(0.0, 0.9, inner));
        col = mix(col, float3(1.0, 0.78, 0.46), smoothstep(0.55, 1.0, inner) * 0.55);
        col *= 1.0 - 0.32 * (1.0 - smoothstep(0.0, 0.07, ribs));
        over(acc, col, cover(body, aa));
    }
    // Caps
    float topC = sdBox(p - float2(0, len + capH * 0.5), float2(rad.x * 0.46, capH * 0.55), 0.6);
    float botY = len + capH + rad.y * 2.0;
    float botC = sdBox(p - float2(0, botY + capH * 0.45), float2(rad.x * 0.38, capH * 0.5), 0.6);
    float3 capCol = gold * (0.75 + 0.35 * saturate(0.5 - p.x / (rad.x * 0.5)));
    over(acc, capCol, cover(topC, aa));
    over(acc, capCol, cover(botC, aa));
    // Tassel
    float ty = p.y - (botY + capH);
    if (ty > 0.0 && ty < R * 1.15) {
        float w = 0.8 + ty * 0.28;
        float sway = sin(time * 2.0 + seed * 20.0) * ty * 0.04;
        float tx = p.x - sway;
        float threads = 0.75 + 0.25 * sin(tx * 9.0);
        float td = abs(tx) - w;
        over(acc, float3(0.82, 0.09, 0.07) * threads, cover(td, aa) * (1.0 - smoothstep(R * 0.9, R * 1.15, ty)));
        over(acc, gold, cover(length(p - float2(0, botY + capH + 1.2)) - 1.3, aa));
    }
    return acc * in.a.w;
}

float4 skyLanternF(SpOut in, float aa) {
    float2 p = in.local;
    float R = in.a.z;
    float flick = in.c.x;
    float t = saturate((p.y + R) / (R * 1.9));
    float halfW = mix(R * 0.78, R * 0.56, t);
    float d = max(abs(p.x) - halfW, max(-R - p.y, p.y - R * 0.9));
    float top = length((p - float2(0, -R * 0.55)) / float2(R * 0.78, R * 0.5)) - 1.0;
    d = p.y < -R * 0.55 ? top * R * 0.5 : d;
    float3 paper = mix(float3(0.98, 0.6, 0.26), float3(1.0, 0.9, 0.62), t * t) * flick;
    paper *= 0.9 + 0.1 * sin(p.x / max(halfW, 0.1) * 6.0);
    float cv = cover(d, aa);
    float2 gq = p / float2(R * 1.2, R * 1.3);
    float glow = exp(-dot(gq, gq) * 1.3) * 0.42 * flick;
    float4 acc = float4(float3(1.0, 0.55, 0.2) * glow, glow * 0.35);
    over(acc, paper, cv);
    float flame = length((p - float2(0, R * 0.78)) / float2(R * 0.2, R * 0.3)) - 1.0;
    over(acc, float3(1.0, 0.95, 0.75), cover(flame * R * 0.2, aa) * flick);
    return acc * in.a.w;
}

float4 crackerF(SpOut in, float aa) {
    float2 p = in.local;
    int n = int(in.b.z + 0.5), left = int(in.b.w + 0.5);
    float4 acc = float4(0);
    float fuseEnd = 8.0 + float(n - 1) * 3.4 + 3.0;
    over(acc, float3(0.35, 0.22, 0.12), cover(abs(p.x) - 0.4, aa) * step(p.y, fuseEnd) * step(-2.0, p.y));
    for (int k = n - 1; k >= n - left; k--) {
        float y = 8.0 + float(n - 1 - k) * 3.4;
        float s = (k % 2 == 0) ? -1.0 : 1.0;
        float2 a = float2(0.6 * s, y), b = float2(5.2 * s, y + 2.6);
        float hb;
        float d = sdSeg(p, a, b, hb) - 1.25;
        float band = step(abs(hb - 0.5), 0.12);
        float3 col = mix(float3(0.82, 0.08, 0.06), float3(0.95, 0.75, 0.32), band);
        col *= 0.75 + 0.35 * saturate(0.5 - (p.y - y) * 0.4);
        over(acc, col, cover(d, aa));
    }
    return acc * in.a.w;
}

float4 qingF(SpOut in, float aa) {
    float2 p = in.local;
    float R = in.a.z;
    float4 acc = float4(0);
    // The red packet, tied above
    float2 rp = p - float2(0, -R - 5.0);
    float env = sdBox(rp, float2(3.6, 4.8), 0.6);
    float3 red = float3(0.86, 0.1, 0.09) * (0.85 + 0.25 * saturate(0.5 - rp.x / 4.0));
    over(acc, red, cover(env, aa));
    over(acc, float3(0.98, 0.78, 0.32), cover(abs(length(rp - float2(0, 0.6)) - 1.7) - 0.4, aa));
    over(acc, float3(0.98, 0.78, 0.32), cover(abs(env + 0.7) - 0.25, aa) * 0.8);
    // The lettuce: a ruffled ball of leaves
    float a = atan2(p.y, p.x);
    float r = R * (1.0 + 0.07 * sin(a * 9.0) + 0.04 * sin(a * 17.0 + 1.3));
    float d = length(p) - r;
    float2 q = p / R;
    float3 n = float3(q.x, -q.y, sqrt(max(1.0 - dot(q, q), 0.0)));
    float lit = saturate(dot(n, normalize(float3(-0.5, 0.6, 0.6))) * 0.6 + 0.5);
    float3 leaf = mix(float3(0.3, 0.58, 0.18), float3(0.72, 0.9, 0.42), lit);
    float layers = abs(fract(length(p - float2(R * 0.3, R * 0.6)) / (R * 0.32)) - 0.5);
    leaf *= 0.86 + 0.14 * smoothstep(0.0, 0.2, layers);
    float hb;
    float vein = sdSeg(p, float2(0, R * 0.9), float2(-R * 0.2, -R * 0.6), hb);
    leaf = mix(leaf, float3(0.85, 0.95, 0.7), (1.0 - smoothstep(0.0, 0.7, vein)) * 0.5);
    over(acc, leaf, cover(d, aa));
    over(acc, float3(0.86, 0.1, 0.09), cover(sdBox(p - float2(0, -R * 0.92), float2(R * 0.25, 1.0), 0.4), aa));
    return acc * in.a.w;
}

// A red scroll unrolling downward from a rod: a.xy top centre, a.z width, b.z unrolled 0…1, b.w length.
float4 scrollF(SpOut in, float aa) {
    float2 p = in.local;
    float w = in.a.z * 0.5, len = in.b.w * in.b.z;
    float4 acc = float4(0);
    float paper = sdBox(p - float2(0, len * 0.5 + 1.0), float2(w, len * 0.5 + 0.5), 0.3);
    float3 red = float3(0.78, 0.07, 0.07) * (0.9 + 0.12 * saturate(0.5 - p.x / w));
    float border = max(paper, -(sdBox(p - float2(0, len * 0.5 + 1.0), float2(w - 1.6, len * 0.5 - 1.2), 0.3)));
    over(acc, red, cover(paper, aa));
    over(acc, float3(0.95, 0.74, 0.3), cover(abs(border + 0.8) - 0.35, aa) * step(-0.1, border + 1.6));
    for (int e = 0; e < 2; e++) {
        float y = e == 0 ? 0.0 : len + 1.5;
        float rod = sdBox(p - float2(0, y), float2(w + 2.6, 1.3), 1.2);
        float3 wood = float3(0.42, 0.2, 0.1) * (0.8 + 0.4 * saturate(0.5 - (p.y - y) * 0.4));
        over(acc, wood, cover(rod, aa));
        for (int s = -1; s <= 1; s += 2) over(acc, float3(0.95, 0.74, 0.3), cover(length(p - float2(s * (w + 2.8), y)) - 1.5, aa));
    }
    return acc * in.a.w;
}

float4 festiveF(SpOut in, constant U& u, texture2d<float> moonTex, texture2d<float> skyTex) {
    float aa = 0.8 / u.scale;
    int k = int(in.b.x + 0.5);
    if (k == 15) return scrollF(in, aa);
    if (k == 16) return moonF(in, aa, u.time, moonTex);
    if (k == 17) return rabbitLanternF(in, aa, u.time);
    if (k == 18) return mortarF(in, aa);
    if (k == 19) return mooncakeF(in, aa);
    if (k == 20) return sprigF(in, aa);
    if (k == 21) return dropF(in, aa);
    if (k == 22) return teruF(in, aa);
    if (k == 23) return umbrellaF(in, aa);
    if (k == 24) return acornF(in, aa);
    if (k == 25) return rakeF(in, aa);
    if (k == 26) return pumpkinF(in, aa);
    if (k == 27) return batF(in, aa);
    if (k == 28) return milkyWayF(in, aa, skyTex);
    if (k == 29) return sasaF(in, aa);
    if (k == 30) return tanzakuF(in, aa);
    if (k == 11) return lanternF(in, aa, u.time);
    if (k == 12) return skyLanternF(in, aa);
    if (k == 13) return crackerF(in, aa);
    return qingF(in, aa);
}
"""#
