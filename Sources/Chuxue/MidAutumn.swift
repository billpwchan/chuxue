import Foundation
import simd

/// Mid-Autumn: a full moon rises behind the windows with clouds drifting past it, and jade
/// rabbits pound mochi on the Dock. ⌥-click drops a mooncake for them; ⌥-hold carries a
/// rabbit lantern that they follow.
final class MidAutumn {
    struct Cloud { var p: V2; var r: Float; var v: Float; var seed: Float; var a: Float }
    struct Cake { var id: Int; var p: V2; var v: V2; var surf: Surface?; var bites = 0; var age: Float = 0; var rot: Float; var vr: Float; var held = false }
    struct Mortar { var x: Float; var surf: Surface; var t: Float = 0; var squash: Float = 0; var done = false }

    unowned let world: World
    var active = false
    private(set) var rise: Float = 0
    private(set) var clouds: [Cloud] = []
    var cakes: [Cake] = []
    var mortar: Mortar?
    private(set) var lantern: (ball: V2, v: V2)?
    private var lanternFace: Float = 1
    private var clock: Float = 0
    private var nextCake = 1

    init(world: World) { self.world = world }

    func reset() { rise = 0; clouds.removeAll(); cakes.removeAll(); mortar = nil; lantern = nil }

    var moon: (p: V2, r: Float)? {
        guard active, let s = world.desk.screens.first else { return nil }
        let r = Float(min(s.width, s.height)) * 0.085
        let e = smoothf(rise)
        let x = Float(s.minX) + Float(s.width) * 0.76
        let y = Float(s.minY) + Float(s.height) * mixf(0.52, 0.25, e)
        return (V2(x, y), r)
    }

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        guard active else { if rise > 0 { reset() }; return }
        rise = min(rise + dt / 14, 1)
        if let m = moon, let s = world.desk.screens.first {
            if clouds.count < 4 && rng.chance(dt * 0.15) {
                let left = rng.chance(0.5)
                let v = rng.r(6, 12) * (left ? 1 : -1)
                clouds.append(Cloud(p: V2(left ? Float(s.minX) - 120 : Float(s.maxX) + 120, m.p.y + rng.r(-m.r * 1.4, m.r * 1.2)),
                                    r: rng.r(m.r * 0.6, m.r * 1.1), v: v, seed: rng.r(0, 50), a: rng.r(0.25, 0.45)))
            }
            for i in clouds.indices { clouds[i].p.x += (clouds[i].v + world.wind * 0.05) * dt }
            clouds.removeAll { $0.p.x < Float(s.minX) - 200 || $0.p.x > Float(s.maxX) + 200 }
        }
        updateCakes(dt)
        if var m = mortar {
            m.t += dt
            m.squash = max(m.squash - dt * 6, 0)
            mortar = m
        }
        if held {
            var l = lantern ?? (pointer + V2(0, 36), V2.zero)
            let anchor = pointer + V2(0, 2)
            l.v += V2(0, 280) * dt
            l.v *= max(0, 1 - dt * 2)
            l.ball += l.v * dt
            let d = l.ball - anchor
            let len = simd_length(d)
            if len > 32 { let n = d / len; l.ball = anchor + n * 32; let out = simd_dot(l.v, n); if out > 0 { l.v -= n * out } }
            lantern = l
            if world.cursorV.x > 40 { lanternFace = 1 } else if world.cursorV.x < -40 { lanternFace = -1 }
        } else { lantern = nil }
    }

    // MARK: Mooncakes

    /// ⌥-click: a mooncake drops from the pointer and lands where it lands.
    func dropCake(at p: V2) {
        guard cakes.count < 6 else { return }
        cakes.append(Cake(id: nextCake, p: p, v: V2(rng.r(-30, 30), -60), rot: rng.r(-0.3, 0.3), vr: rng.r(-4, 4)))
        nextCake += 1
    }

    private func updateCakes(_ dt: Float) {
        for i in cakes.indices {
            var c = cakes[i]
            c.age += dt
            if c.held { cakes[i] = c; continue }
            if let s = c.surf {
                if !s.alive || s.cell(c.p.x) == nil { c.surf = nil } else { c.p.y = s.topAt(c.p.x) - 4.6; c.rot *= max(0, 1 - dt * 10) }
            } else {
                let y0 = c.p.y
                c.v.y += 900 * dt
                c.p += c.v * dt
                c.rot += c.vr * dt
                if c.v.y > 0, let (s, t) = world.landing(x: c.p.x, y0: y0, y1: c.p.y + 4.6) {
                    c.surf = s; c.p.y = t - 4.6
                    if c.v.y > 260 { c.v = V2(c.v.x * 0.4, -c.v.y * 0.25); c.surf = nil; c.p.y -= 1 } else { c.v = .zero }
                }
            }
            cakes[i] = c
        }
        cakes.removeAll { $0.bites >= 4 || $0.p.y > world.maxY + 40 }
    }

    // MARK: Emit

    func emit(sky back: inout [SpriteGPU], front: inout [SpriteGPU], glass: inout [SpriteGPU], fade: Float) {
        guard active, let m = moon else { return }
        let veil = smoothf(rise * 3) * 0.42 * fade
        for s in world.desk.screens {
            back.append(SpriteGPU(a: V4(Float(s.minX), Float(s.minY), 0, veil), b: V4(SK.veil.rawValue, 0.02, 0.03, 0.07),
                                  c: V4(Float(s.width), Float(s.height), 0, 0)))
        }
        back.append(SpriteGPU(a: V4(m.p.x, m.p.y, m.r, fade * smoothf(rise * 4)), b: V4(SK.moon.rawValue, 0, 0, 0), c: .zero))
        for c in clouds {
            let lit = max(0, 1 - simd_distance(c.p, m.p) / (m.r * 4))
            let col = V3(0.32, 0.36, 0.5) + V3(0.55, 0.5, 0.4) * lit
            back.append(sprite(.smoke, c.p, r: c.r, a: c.a * fade, seed: c.seed, w: 1, c: V4(col.x, col.y, col.z, 1)))
            back.append(sprite(.smoke, c.p + V2(c.r * 0.7, c.r * 0.1), r: c.r * 0.7, a: c.a * 0.8 * fade, seed: c.seed + 3, w: 1, c: V4(col.x, col.y, col.z, 1)))
        }
        if let mo = mortar {
            let y = mo.surf.topAt(mo.x)
            let inUse = world.cast.men.contains { $0.act == .pound && $0.prop > 1.5 }
            front.append(SpriteGPU(a: V4(mo.x, y, 9, fade), b: V4(SK.mortar.rawValue, 0, mo.squash, inUse ? 0 : 1), c: .zero))
        }
        for c in cakes {
            front.append(SpriteGPU(a: V4(c.p.x, c.p.y, c.held ? 6.4 : 7.5, fade), b: V4(SK.mooncake.rawValue, c.rot, Float(c.bites), 0),
                                   c: V4(c.held ? 1 : 0, 0, 0, 0)))
        }
        if let l = lantern {
            glass.append(SpriteGPU(a: V4(world.cursor.x, world.cursor.y + 2, 0.6, fade), b: V4(SK.wire.rawValue, 0.45, 0.33, 0.2),
                                   c: V4(l.ball.x, l.ball.y - 8, 0, 0)))
            let sway = atan2(l.ball.x - world.cursor.x, l.ball.y - world.cursor.y)
            glass.append(SpriteGPU(a: V4(l.ball.x, l.ball.y, 11, fade), b: V4(SK.rabbitLantern.rawValue, -sway * 0.6, 0, 0), c: V4(lanternFace, 0, 0, 0)))
            glass.append(sprite(.glow, l.ball, r: 46, a: 0.35 * fade, w: 1, c: V4(1, 0.62, 0.3, 1)))
        }
    }

    func light(at q: V2) -> V3 {
        var acc = V3(0, 0, 0)
        if let m = moon { acc += V3(0.18, 0.2, 0.26) * smoothf(rise * 3) * (1 - min(abs(q.x - m.p.x) / 2400, 0.5)) }
        if let l = lantern {
            let d = simd_distance(l.ball, q) / 120
            acc += V3(1, 0.6, 0.3) * (0.7 / (1 + d * d * 3))
        }
        return acc
    }
}

/// The moon (16), a rabbit lantern (17), a mochi mortar (18), a mooncake (19).
let moonShaderSource = #"""

float4 moonF(SpOut in, float aa, float time, texture2d<float> tex) {
    float2 p = in.local;
    float R = in.a.z;
    float d = length(p) - R;
    float2 q = p / R;
    float r = length(q);
    // Halo: a wide warm bloom and a tight bright ring
    float halo = exp(-max(r - 1.0, 0.0) * 1.8) * 0.2 + exp(-max(r - 1.0, 0.0) * 8.0) * 0.28;
    float4 acc = float4(float3(1.0, 0.86, 0.62) * halo, halo * 0.55);
    if (d < aa * 2.0) {
        // The near side from NASA's LRO colour map (lon/lat −90…90 in the texture), seen face-on
        float3 n = float3(q.x, -q.y, sqrt(max(1.0 - dot(q, q), 0.0)));
        n = normalize(float3(n.x * 0.995 + n.z * 0.1, n.y * 0.996 - n.z * 0.09, n.z));
        float lon = atan2(n.x, n.z), lat = asin(clamp(n.y, -1.0, 1.0));
        float2 uv = float2(lon / M_PI_F + 0.5, 0.5 - lat / M_PI_F);
        constexpr sampler sm(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float3 c = tex.get_width() > 1 ? tex.sample(sm, uv).rgb : float3(0.75);
        float z = n.z;
        float lum = pow(saturate(dot(c, float3(0.3, 0.59, 0.11))), 1.2) * 1.55;
        lum *= mix(0.8, 1.0, pow(saturate(z), 0.3));
        lum = 0.22 + 0.86 * lum;
        // Maria stay a cool grey; the bright highlands take the harvest moon's warmth
        c = lum * mix(float3(0.9, 0.88, 0.86), float3(1.03, 0.95, 0.8), smoothstep(0.4, 1.0, lum));
        // A low moon (b.w) through more air: amber
        c = mix(c, c * float3(1.12, 0.78, 0.5), in.b.w * 0.85);
        over(acc, saturate(c), cover(d, aa));
    }
    return acc * in.a.w;
}

// 兔子灯: a paper rabbit lit from inside, facing c.x (±1)
float4 rabbitLanternF(SpOut in, float aa, float time) {
    float2 p = in.local;
    float R = in.a.z;
    p.x *= in.c.x >= 0.0 ? 1.0 : -1.0;
    float flick = 0.93 + 0.07 * sin(time * 9.0 + in.a.x * 0.1) * sin(time * 5.3);
    float4 acc = float4(0);
    float3 hot = float3(1.0, 0.93, 0.74) * flick, warm = float3(1.0, 0.66, 0.36);
    // Body: lit from the middle, paper ribs, a darker frame at the edge
    float2 bq = p / float2(R * 1.15, R * 0.78);
    float body = (length(bq) - 1.0) * R * 0.78;
    float3 col = mix(hot, warm, smoothstep(0.1, 1.0, length(bq)));
    col *= 0.93 + 0.07 * cos(p.x / R * 10.0);
    col *= 0.72 + 0.28 * smoothstep(-1.6, -0.4, body);
    over(acc, col, cover(body, aa));
    // Tail
    float2 tc = float2(-R * 1.12, -R * 0.2);
    float tail = length(p - tc) - R * 0.24;
    over(acc, mix(hot, warm, 0.5) * (0.75 + 0.25 * smoothstep(-0.8, -0.2, tail)), cover(tail, aa));
    // Ears, then the head in front of them
    float2 hcn = float2(R * 0.98, -R * 0.5);
    for (int e = 0; e < 2; e++) {
        float2 b0 = hcn + (e == 0 ? float2(-R * 0.16, -R * 0.3) : float2(R * 0.1, -R * 0.36));
        float2 b1 = hcn + (e == 0 ? float2(-R * 0.5, -R * 1.32) : float2(R * 0.02, -R * 1.42));
        float hb;
        float ear = sdSeg(p, b0, b1, hb) - R * mix(0.16, 0.19, sin(hb * 3.14159));
        over(acc, mix(hot, warm, 0.4 + 0.3 * hb) * (0.74 + 0.26 * smoothstep(-0.9, -0.3, ear)), cover(ear, aa));
        float inner = sdSeg(p, mix(b0, b1, 0.2), mix(b0, b1, 0.85), hb) - R * 0.06;
        over(acc, float3(0.95, 0.38, 0.4), cover(inner, aa) * 0.75);
    }
    float head = length((p - hcn) / float2(1.05, 1.0)) - R * 0.5;
    float3 hcol = mix(hot, warm, smoothstep(0.0, R * 0.55, length(p - hcn - float2(-R * 0.1, R * 0.1))));
    hcol *= 0.72 + 0.28 * smoothstep(-1.4, -0.4, head);
    over(acc, hcol, cover(head, aa));
    // A red eye, a pink nose
    over(acc, float3(0.85, 0.08, 0.1), cover(length(p - hcn - float2(R * 0.2, -R * 0.06)) - R * 0.09, aa));
    over(acc, float3(0.95, 0.45, 0.5), cover(length(p - hcn - float2(R * 0.47, R * 0.08)) - R * 0.06, aa));
    // A red paper flower on the back
    float2 fc = float2(-R * 0.15, -R * 0.74);
    float2 fp = p - fc;
    float fa = atan2(fp.y, fp.x);
    float flower = length(fp) - R * (0.2 + 0.07 * cos(fa * 5.0));
    over(acc, float3(0.88, 0.1, 0.12), cover(flower, aa));
    over(acc, float3(1.0, 0.78, 0.3), cover(length(fp) - R * 0.07, aa));
    return acc * in.a.w;
}

float4 mortarF(SpOut in, float aa) {
    float2 p = in.local;            // y grows downward; the ground is y = 0
    float R = in.a.z;
    float sq = in.b.z;
    float H = R * 1.15;
    float4 acc = float4(0);
    // The pestle resting in the bowl, leaning out (behind the front of the mortar)
    if (in.b.w > 0.5) {
        float hb;
        float st = sdSeg(p, float2(R * 0.15, -H + 2.0), float2(R * 1.05, -H - R * 1.55), hb) - mix(1.15, 0.95, hb);
        float3 w = float3(0.8, 0.62, 0.42) * (0.85 + 0.2 * hb);
        over(acc, w, cover(st, aa));
    }
    float t = saturate(-p.y / H);
    float halfW = R * (1.0 - 0.09 * sin(t * 3.14159)) * mix(1.0, 1.04, t);
    float body = max(abs(p.x) - halfW, max(p.y, -p.y - H));
    float xn = p.x / halfW;
    float3 wood = float3(0.6, 0.38, 0.22);
    float shade = 0.62 + 0.42 * sqrt(saturate(1.0 - xn * xn)) * (0.85 + 0.15 * saturate(-xn));
    float grain = 0.94 + 0.06 * sin(xn * 9.0 + sin(p.y * 0.35) * 0.8);
    float3 col = wood * shade * grain;
    col = mix(col, col * 0.7, smoothstep(0.5, 0.0, abs(p.y + H * 0.5)) * 0.0 + smoothstep(H * 0.12, 0.0, -p.y) * 0.25);
    over(acc, col, cover(body, aa));
    // The rim, seen a little from above: a lit lip, a dark bowl, and the white mochi in it
    float2 rc = float2(0, -H);
    float lip = length((p - rc) / float2(halfW * 1.02, R * 0.3)) - 1.0;
    over(acc, wood * 1.25, cover(lip * R * 0.3, aa));
    float bowl = length((p - rc - float2(0, 0.2)) / float2(halfW * 0.8, R * 0.21)) - 1.0;
    over(acc, wood * 0.42, cover(bowl * R * 0.21, aa));
    float2 mc = rc + float2(0, 0.6 - sq * 0.2);
    float mochi = length((p - mc) / float2(halfW * (0.64 + 0.1 * sq), R * (0.2 - 0.06 * sq) + 1.0)) - 1.0;
    mochi = max(mochi, (p.y - (rc.y + R * 0.2)));
    float3 mcol = float3(1.0, 0.99, 0.96) * (0.88 + 0.12 * saturate(-(p.y - mc.y) * 0.5 + 0.5));
    over(acc, mcol, cover(mochi * R * 0.2, aa));
    return acc * in.a.w;
}

float4 mooncakeF(SpOut in, float aa) {
    float2 p = in.local;
    float R = in.a.z;
    int bites = int(in.b.z + 0.5);
    bool held = in.c.x > 0.5;
    float4 acc = float4(0);
    float a = atan2(p.y, p.x);
    float2 q = held ? p : p / float2(1.0, 0.6);
    float rr = length(q);
    float d = rr - (R + 0.45 * cos(a * 12.0));
    // Bites come out of the top edge (local y up is negative)
    for (int i = 0; i < 4; i++) {
        if (i < bites) {
            float ang = -1.5708 + (float(i) - 1.5) * 0.55;
            d = max(d, -(length(q - float2(cos(ang), sin(ang)) * R * 1.02) - R * 0.36));
        }
    }
    float3 gold = float3(0.95, 0.64, 0.28), deep = float3(0.66, 0.36, 0.13);
    float3 col;
    if (held) {
        float edge = smoothstep(R * 0.68, R * 0.95, rr);
        col = mix(gold, deep, edge * 0.7);
        // The embossed face: a raised ring and a four-petal flower in the middle
        float ring = abs(rr - R * 0.62) - 0.35;
        col = mix(col, gold * 1.18, (1.0 - smoothstep(0.0, 0.6, ring)) * 0.8);
        float pa = atan2(p.y, p.x);
        float petal = rr - R * (0.22 + 0.16 * abs(cos(pa * 2.0)));
        col = mix(col, gold * 1.2, (1.0 - smoothstep(-0.2, 0.4, petal)) * 0.85);
        col *= 0.92 + 0.14 * saturate(-p.y / R * 0.5 + 0.5);
        // Bite edges show the lotus paste and a salted egg yolk
        float inBite = 0.0;
        for (int i = 0; i < 4; i++) {
            if (i < bites) {
                float ang = -1.5708 + (float(i) - 1.5) * 0.55;
                float bd = length(q - float2(cos(ang), sin(ang)) * R * 1.02) - R * 0.36;
                inBite = max(inBite, 1.0 - smoothstep(0.0, 1.1, bd));
            }
        }
        col = mix(col, float3(0.72, 0.5, 0.3), inBite * 0.9);
        float yolk = length(p - float2(0, -R * 0.1)) - R * 0.28;
        col = mix(col, float3(0.98, 0.62, 0.15), inBite * (1.0 - smoothstep(-0.2, 0.4, yolk)));
    } else {
        float side = step(0.0, p.y - 0.3);
        col = mix(gold, deep, side);
        float ring = abs(length(p / float2(1.0, 0.6)) - R * 0.6) - 0.3;
        col = mix(col, gold * 1.15, (1.0 - smoothstep(0.0, 0.5, ring)) * (1.0 - side) * 0.8);
    }
    over(acc, col, cover(held ? d : d * 0.6, aa));
    return acc * in.a.w;
}
"""#
