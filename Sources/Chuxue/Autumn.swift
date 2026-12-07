import Foundation
import simd

/// 红叶: maple and ginkgo leaves come down and lie in drifts on the Dock and the window tops, and
/// now and then a gust sweeps a flurry of them off. Squirrels live there. ⌥-click drops a few acorns
/// for them; ⌥-hold takes up a bamboo rake, and leaves raked into a heap are something a squirrel
/// cannot resist diving into.
/// The last week of October it turns to Halloween: jack-o'-lanterns, a low moon, bats.
final class Autumn {
    struct Acorn { var id: Int; var p: V2; var v: V2; var surf: Surface?; var rot: Float; var vr: Float
                   var age: Float = 0; var held = false; var buried = false; var eaten = false }
    struct Pumpkin { var fx: Float; var r: Float; var face: Float; var flare: Float = 0; var seed: Float }
    struct Bat { var p: V2; var v: V2; var phase: Float; var r: Float; var seed: Float; var age: Float = 0 }

    unowned let world: World
    var active = false
    var halloween = false
    var acorns: [Acorn] = []
    private(set) var pumpkins: [Pumpkin] = []
    private(set) var bats: [Bat] = []
    private var clock: Float = 0
    private var nextId = 1
    private var nextBats: Float = 6
    private var dusk: Float = 0
    private lazy var gust = Gust(world: world, kind: 5, size: 13...19, nearSize: 26...36, rate: 120)
    /// The rake in hand: where its tines touch, how it leans, how fast it moves.
    private(set) var rake: (p: V2, tilt: Float, v: V2)?
    private var lastRake: V2?
    private var rakeCarry: Float = 0
    /// Where the rake has gathered leaves, for a squirrel to find.
    var heap: (surf: Surface, x: Float)?

    /// A raked heap worth diving into: its top and where.
    func raked() -> (Surface, Float)? {
        guard let h = heap, h.surf.alive, rake == nil else { return nil }
        var best: (Float, Float)?
        for dx in stride(from: Float(-14), through: 14, by: 2) {
            guard let i = h.surf.cell(h.x + dx), h.surf.vis[i] != 0 else { continue }
            if best == nil || h.surf.h[i] > best!.1 { best = (h.x + dx, h.surf.h[i]) }
        }
        guard let b = best, b.1 > 4 else { return nil }
        return (h.surf, b.0)
    }

    init(world: World) { self.world = world }

    func reset() { acorns.removeAll(); bats.removeAll(); pumpkins.removeAll(); rake = nil; lastRake = nil; dusk = 0; heap = nil; gust.reset() }

    var moon: (p: V2, r: Float)? {
        guard active, halloween, let s = world.desk.screens.first else { return nil }
        let r = Float(min(s.width, s.height)) * 0.07
        return (V2(Float(s.minX) + Float(s.width) * 0.8, Float(s.minY) + Float(s.height) * mixf(0.3, 0.19, smoothf(dusk))), r)
    }

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        gust.update(dt, active: active)
        guard active else { if !acorns.isEmpty || !pumpkins.isEmpty || !bats.isEmpty { reset() }; return }
        dusk = min(dusk + dt / 10, 1)
        updateAcorns(dt)
        if halloween {
            if pumpkins.isEmpty {
                pumpkins = [Pumpkin(fx: 0.12, r: 13.5, face: 0, seed: rng.f()), Pumpkin(fx: 0.165, r: 9, face: 1, seed: rng.f()),
                            Pumpkin(fx: 0.87, r: 11.5, face: 2, seed: rng.f())]
                nextBats = clock + 3
            }
            for i in pumpkins.indices {
                if let p = pumpkinBase(pumpkins[i]), simd_distance(pointer, p - V2(0, pumpkins[i].r)) < pumpkins[i].r * 2.2 {
                    pumpkins[i].flare = min(pumpkins[i].flare + dt * 4, 1)
                } else { pumpkins[i].flare = max(pumpkins[i].flare - dt * 1.5, 0) }
            }
            updateBats(dt)
        } else if !pumpkins.isEmpty || !bats.isEmpty { pumpkins.removeAll(); bats.removeAll() }
        if held { rakeLeaves(dt, pointer) } else { rake = nil; lastRake = nil }
    }

    // MARK: Acorns

    /// ⌥-click: a few acorns drop from the pointer and bounce where they land.
    func dropAcorns(at p: V2) {
        guard acorns.filter({ !$0.buried }).count < 9 else { return }
        for k in 0..<3 {
            acorns.append(Acorn(id: nextId, p: p + V2(Float(k - 1) * 4, rng.r(-3, 3)), v: V2(rng.r(-70, 70), rng.r(-120, -30)),
                                rot: rng.r(-0.5, 0.5), vr: rng.r(-8, 8)))
            nextId += 1
        }
    }

    private func updateAcorns(_ dt: Float) {
        for i in acorns.indices {
            var a = acorns[i]
            a.age += dt
            if a.held || a.buried { acorns[i] = a; continue }
            if let s = a.surf {
                if !s.alive || s.cell(a.p.x) == nil { a.surf = nil }
                else {
                    // Roll to a stop
                    a.p.x += a.v.x * dt
                    a.rot += a.v.x * dt / 3
                    a.v.x *= max(0, 1 - dt * 3)
                    if s.cell(a.p.x) == nil { a.surf = nil } else { a.p.y = s.topAt(a.p.x) - 3.2 }
                }
            } else {
                let y0 = a.p.y
                a.v.y += 900 * dt
                a.p += a.v * dt
                a.rot += a.vr * dt
                if a.v.y > 0, let (s, t) = world.landing(x: a.p.x, y0: y0, y1: a.p.y + 3.2) {
                    a.p.y = t - 3.2
                    if a.v.y > 160 { a.v = V2(a.v.x * 0.6, -a.v.y * 0.38); a.vr *= 0.6 }
                    else { a.surf = s; a.v.y = 0 }
                }
            }
            acorns[i] = a
        }
        acorns.removeAll { $0.eaten || $0.p.y > world.maxY + 40 }
    }

    // MARK: The rake

    /// The tines comb the leaves along the ledge in the direction the rake moves, so they gather
    /// in a heap ahead of it; a flick throws them up.
    private func rakeLeaves(_ dt: Float, _ p: V2) {
        let v = (p - (lastRake ?? p)) / max(dt, 1e-3)
        lastRake = p
        var r = rake ?? (p, 0, .zero)
        r.v += (v - r.v) * min(dt * 10, 1)
        r.tilt += (clampf(-r.v.x * 0.0008, -0.45, 0.45) - r.tilt) * min(dt * 8, 1)
        r.p = p
        rake = r
        guard abs(r.v.x) > 20 else { return }
        let dir: Float = r.v.x > 0 ? 1 : -1
        for s in world.surfaces where s.alive {
            guard p.x > s.x0 - 12, p.x < s.x1 + 12 else { continue }
            let top = s.topAt(clampf(p.x, s.x0, s.x1))
            guard p.y > top - 9, p.y < top + 5 else { continue }
            // Take from under the tines, put it down just ahead of them.
            var moved: Float = 0
            let take = min(abs(r.v.x) * dt * 0.06, 0.9)
            for dx in stride(from: Float(-10), through: 10, by: 1) {
                guard let i = s.cell(p.x + dx), s.vis[i] != 0 else { continue }
                let m = min(s.h[i], take * (1 - abs(dx) / 12))
                s.h[i] -= m
                moved += m
            }
            if moved > 0 {
                let ahead = p.x + dir * rng.r(11, 15)
                if s.cell(ahead) != nil { s.deposit(ahead, area: moved, width: 5); heap = (s, ahead) }
                rakeCarry += moved
                if rakeCarry > 1.2 {
                    rakeCarry = 0
                    world.scatter(V2(p.x + dir * 8, top - 2), v: V2(dir * rng.r(20, 60) + r.v.x * 0.1, -rng.r(30, 90)), kind: 5, size: rng.r(9, 13))
                }
            }
            if abs(r.v.x) > 650 {
                for _ in 0..<2 {
                    world.scatter(V2(p.x + rng.r(-6, 6), top - 2), v: V2(r.v.x * rng.r(0.25, 0.5), -rng.r(120, 240)), kind: 5, size: rng.r(10, 15))
                }
            }
        }
    }

    // MARK: Halloween

    func pumpkinBase(_ k: Pumpkin) -> V2? {
        guard let s = world.stage else { return nil }
        let x = mixf(s.x0, s.x1, k.fx)
        return V2(x, s.y + 0.6)
    }

    private func updateBats(_ dt: Float) {
        if clock > nextBats, let s = world.desk.screens.first {
            nextBats = clock + rng.r(12, 22)
            let left = rng.chance(0.5)
            // Often across the face of the moon
            let y = moon.map { $0.p.y + rng.r(-$0.r, $0.r) } ?? Float(s.minY) + Float(s.height) * rng.r(0.14, 0.4)
            for _ in 0..<Int(rng.r(2, 5)) {
                bats.append(Bat(p: V2(left ? Float(s.minX) - rng.r(20, 120) : Float(s.maxX) + rng.r(20, 120), y + rng.r(-40, 40)),
                                v: V2((left ? 1 : -1) * rng.r(140, 200), rng.r(-10, 10)), phase: rng.r(0, 6.28), r: rng.r(4.2, 6), seed: rng.r(0, 40)))
            }
        }
        for i in bats.indices {
            var b = bats[i]
            b.age += dt
            b.phase += dt * rng.r(15, 19)
            // Fluttering, darting flight
            b.v.y += (noise1(clock * 1.7 + b.seed) * 160 - b.v.y) * min(dt * 3, 1)
            b.p += b.v * dt
            bats[i] = b
        }
        bats.removeAll { $0.age > 3 && ($0.p.x < world.minX - 150 || $0.p.x > world.maxX + 150) }
    }

    // MARK: Emit

    func emit(sky: inout [SpriteGPU], front: inout [SpriteGPU], glass: inout [SpriteGPU], fade: Float) {
        guard active else { return }
        if halloween {
            world.skyVeil(&sky, alpha: 0.72 * smoothf(dusk) * fade, zenith: V3(0.05, 0.02, 0.09), warmth: 0.8)
            if let m = moon {
                sky.append(SpriteGPU(a: V4(m.p.x, m.p.y, m.r, fade * smoothf(dusk * 2)), b: V4(SK.moon.rawValue, 0, 0, 1), c: .zero))
                sky.append(sprite(.glow, m.p, r: m.r * 3.2, a: 0.16 * fade * smoothf(dusk * 2), w: 1, c: V4(1, 0.7, 0.4, 1)))
            }
            for b in bats {
                let dir: Float = b.v.x >= 0 ? 1 : -1
                sky.append(SpriteGPU(a: V4(b.p.x, b.p.y, b.r, fade), b: V4(SK.bat.rawValue, atan2(b.v.y, abs(b.v.x)) * dir * -0.5, sin(b.phase), dir), c: .zero))
            }
            for k in pumpkins {
                guard let base = pumpkinBase(k) else { continue }
                let fl = flicker(k)
                front.append(SpriteGPU(a: V4(base.x, base.y, k.r, fade), b: V4(SK.pumpkin.rawValue, 0, k.face, fl), c: .zero))
                front.append(sprite(.glow, base - V2(0, k.r * 0.9), r: k.r * 5, a: (0.22 + 0.1 * fl) * fade, w: 1, c: V4(1, 0.55, 0.15, 1)))
            }
        }
        for a in acorns where !a.buried {
            front.append(SpriteGPU(a: V4(a.p.x, a.p.y, 3.0, fade), b: V4(SK.acorn.rawValue, a.rot, 0, 0), c: .zero))
        }
        if let r = rake {
            glass.append(SpriteGPU(a: V4(r.p.x, r.p.y, 1, fade), b: V4(SK.rake.rawValue, r.tilt, 0, 0), c: .zero))
        }
    }

    private func flicker(_ k: Pumpkin) -> Float {
        let f = 0.75 + 0.15 * noise1(clock * 7 + k.seed * 30) + 0.1 * noise1(clock * 17 + k.seed * 9)
        return min(f + k.flare * 0.6, 1.6)
    }

    func light(at q: V2) -> V3 {
        guard active, halloween else { return .zero }
        var acc = V3(0, 0, 0)
        for k in pumpkins {
            guard let b = pumpkinBase(k) else { continue }
            let d = simd_distance(b - V2(0, k.r), q) / (k.r * 9)
            acc += V3(1, 0.5, 0.15) * (0.75 * flicker(k) / (1 + d * d * 4))
        }
        return acc
    }
}

/// An acorn (24), a bamboo rake (25), a jack-o'-lantern (26), a bat (27).
let autumnShaderSource = #"""

float4 acornF(SpOut in, float aa) {
    float2 p = in.local;             // the nut's middle, y down
    float R = in.a.z;
    float4 acc = float4(0);
    float2 q = p / R;
    float w = 0.74 * (1.0 - 0.3 * saturate(q.y));
    float nut = (length(float2(q.x / w, (q.y - 0.12) / 0.98)) - 1.0) * R * w;
    float2 n = float2(q.x / w, q.y - 0.12);
    float3 brown = float3(0.56, 0.31, 0.13);
    float3 col = brown * (0.62 + 0.5 * saturate(0.55 - n.x * 0.45 - n.y * 0.3));
    col *= 0.94 + 0.06 * cos(q.x * 14.0);
    float spec = 1.0 - smoothstep(0.0, 0.22, length((n - float2(-0.42, -0.1)) / float2(0.5, 1.4)));
    col += spec * 0.45;
    over(acc, col, cover(nut, aa));
    over(acc, float3(0.25, 0.13, 0.05), cover(length(p - float2(0, R * 1.08)) - R * 0.12, aa));
    // The cap: a cup of overlapping scales
    float2 cc = p - float2(0, -R * 0.52);
    float cup = max(length(cc / float2(0.86, 0.44)) - R, cc.y - R * 0.12 + 0.12 * R * (cc.x * cc.x) / (R * R));
    float2 g = float2(cc.x / (R * 0.28) + floor(cc.y / (R * 0.2)) * 0.5, cc.y / (R * 0.2));
    float scale = length(fract(g) - float2(0.5, 0.8));
    float3 capc = float3(0.66, 0.52, 0.32) * (0.8 + 0.25 * smoothstep(0.2, 0.6, scale)) * (0.85 + 0.2 * saturate(-cc.x / R));
    over(acc, capc, cover(cup, aa));
    float hb;
    over(acc, float3(0.45, 0.34, 0.2), cover(sdSeg(p, float2(0, -R * 0.9), float2(R * 0.18, -R * 1.3), hb) - R * 0.1, aa));
    return acc * in.a.w;
}

float4 rakeF(SpOut in, float aa) {
    float2 p = in.local;             // the tines touch at the origin, y down
    float4 acc = float4(0);
    float hb;
    float3 bamboo = float3(0.8, 0.66, 0.4);
    float2 bind = float2(0, -15);
    float2 top = bind + normalize(float2(0.3, -1.0)) * 66.0;
    // Handle, with nodes
    float hd = sdSeg(p, bind, top, hb) - 1.25;
    float3 hc = bamboo * (0.86 + 0.2 * saturate(1.0 - abs((p.x - mix(bind.x, top.x, hb)) / 1.25)));
    hc *= 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.025, abs(fract(hb * 4.0 + 0.3) - 0.5) - 0.47));
    // Tines fanning out from the binding and curling at the tips
    float t = 1e5;
    for (int i = 0; i < 11; i++) {
        float f = float(i) / 10.0 - 0.5;
        float2 tip = float2(f * 30.0, -1.5);
        float2 knee = float2(f * 27.0, -4.0);
        t = min(t, sdSeg(p, bind + float2(f * 2.0, 0), knee, hb) - 0.42);
        t = min(t, sdSeg(p, knee, tip + float2(-1.2 * sign(f + 0.001) * 0.2, 0.0), hb) - 0.38);
        t = min(t, sdSeg(p, tip, tip + float2(-0.8, 1.6), hb) - 0.35);
    }
    over(acc, bamboo * 0.92, cover(t, aa));
    // The cross strip that holds the tines spread
    float k = p.x / 15.0;
    float strip = max(abs(p.y - (-9.0 + 1.6 * k * k)) - 0.55, abs(p.x) - 14.0);
    over(acc, bamboo * 0.75, cover(strip, aa));
    over(acc, hc, cover(hd, aa));
    over(acc, float3(0.45, 0.2, 0.15), cover(sdSeg(p, bind + float2(-1.6, 1.0), bind + float2(1.6, -1.0), hb) - 0.9, aa));
    return acc * in.a.w;
}

float4 pumpkinF(SpOut in, float aa) {
    float2 p = in.local;             // the bottom middle, on the ledge, y down
    float R = in.a.z;
    int face = int(in.b.z + 0.5);
    float fl = in.b.w;
    float4 acc = float4(0);
    float2 c = float2(0, -R * 0.86);
    float2 q = (p - c) / R;
    // Ribs: five lobes side by side
    float d = 1e5;
    float rib = 0.0;
    for (int i = -2; i <= 2; i++) {
        float2 rc = float2(float(i) * 0.36, 0.0);
        float rw = 0.5 - 0.06 * abs(float(i));
        float di = length((q - rc) / float2(rw, 0.86)) - 1.0;
        if (di < d) { rib = (q.x - rc.x) / rw; d = di; }
    }
    d *= R * 0.45;
    float3 orange = float3(0.96, 0.5, 0.08);
    float3 col = orange * (0.55 + 0.55 * (1.0 - rib * rib * 0.7)) * (0.8 + 0.3 * saturate(-q.y * 0.6 + 0.4));
    col = mix(col, float3(0.6, 0.22, 0.03), smoothstep(0.6, 1.0, abs(rib)) * 0.6);
    // Candlelight on the skin from inside
    col += float3(0.3, 0.12, 0.0) * fl * (1.0 - smoothstep(0.0, 0.8, length(q)));
    over(acc, col, cover(d, aa));
    // Stem
    float hb;
    float st = sdSeg(p, c + float2(0, -R * 0.7), c + float2(R * 0.16, -R * 1.12), hb) - mix(R * 0.13, R * 0.09, hb);
    over(acc, float3(0.36, 0.4, 0.16) * (0.8 + 0.3 * hb), cover(st, aa));
    // The carved face, lit from within
    float hole = 1e5;
    float2 f = q;
    if (face == 1) {
        hole = min(hole, length((f - float2(-0.33, -0.18)) / float2(1.0, 1.2)) - 0.15);
        hole = min(hole, length((f - float2(0.33, -0.18)) / float2(1.0, 1.2)) - 0.15);
        float m = length(f - float2(0, -0.05)) - 0.52;
        hole = min(hole, max(m, -(length(f - float2(0, -0.28)) - 0.56)));
    } else {
        for (int e = -1; e <= 1; e += 2) {
            float2 ec = f - float2(e * 0.34, -0.24);
            float tri = max(max(-ec.y - 0.13, ec.y * 0.55 + ec.x * float(e) * 0.95 - 0.07), ec.y * 0.55 - ec.x * float(e) * 0.95 - 0.07);
            if (face == 2) tri = max(max(ec.y - 0.1, -ec.y * 0.6 + ec.x * 0.95 - 0.08), -ec.y * 0.6 - ec.x * 0.95 - 0.08);
            hole = min(hole, tri);
        }
        float2 nc = f - float2(0, 0.0);
        hole = min(hole, max(max(nc.y - 0.06, -nc.y * 0.6 + nc.x - 0.04), -nc.y * 0.6 - nc.x - 0.04));
        float my = 0.3 + 0.12 * f.x * f.x * 2.0;
        float mouth = max(abs(f.y - my) - 0.11, abs(f.x) - 0.5);
        float teeth = max(abs(fract(f.x * 3.2 + 0.25) - 0.5) - 0.18, (f.y - my + 0.11) * (fract(f.x * 1.6 + 0.12) > 0.5 ? 1.0 : -1.0) - 0.06);
        mouth = max(mouth, -max(teeth, abs(f.x) - 0.4));
        hole = min(hole, mouth);
    }
    float3 glowc = mix(float3(1.0, 0.55, 0.1), float3(1.0, 0.92, 0.55), saturate(fl - 0.4));
    float inner = cover(hole * R, aa);
    over(acc, float3(0.5, 0.16, 0.02), cover((hole - 0.03) * R, aa) * step(d, 0.0));
    over(acc, glowc * (0.75 + 0.35 * fl), inner * step(d, 0.0));
    return acc * in.a.w;
}

float4 batF(SpOut in, float aa) {
    float2 p = in.local;             // the body's middle, y down; b.z flap, b.w facing
    float R = in.a.z, flap = in.b.z, dir = in.b.w;
    p.x *= dir;
    float4 acc = float4(0);
    float3 ink = float3(0.08, 0.05, 0.1);
    float body = length((p - float2(0.1 * R, 0)) / float2(0.55, 0.42)) - R;
    body = min(body * 0.42, length(p - float2(0.55 * R, -0.18 * R)) - R * 0.33);
    float d = body;
    for (int i = -1; i <= 1; i += 2) {
        float2 w = float2(abs(p.x - 0.1 * R), p.y);
        if ((p.x - 0.1 * R) * float(i) < 0.0) continue;
        float u = (w.x - 0.2 * R) / (2.5 * R);
        if (u < 0.0 || u > 1.0) continue;
        float lift = flap * 1.3 * R * u;
        float le = -lift - 0.35 * R * sin(3.14159 * u) * (1.0 - 0.4 * flap);
        float te = le + R * 1.0 * pow(1.0 - u, 0.6) - R * 0.32 * abs(sin(3.14159 * 3.0 * u)) * (1.0 - u * 0.3);
        float dw = max(le - w.y, w.y - te);
        d = min(d, dw * 0.7);
    }
    // ears
    for (int e = 0; e < 2; e++) {
        float2 ec = p - float2(0.5 * R + float(e) * 0.22 * R, -0.5 * R);
        float tri = max(max(ec.y - 0.12 * R, -ec.y * 0.4 + ec.x - 0.06 * R), -ec.y * 0.4 - ec.x - 0.06 * R);
        d = min(d, max(tri, -0.42 * R - ec.y - 0.0));
    }
    over(acc, ink, cover(d, aa));
    return acc * in.a.w;
}
"""#
