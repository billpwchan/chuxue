import Foundation
import simd

/// 花吹雪: petals drift down and heap up; now and then a gust tears a flurry loose across the
/// screen. ⌥-hold puts a sprig of blossom in your hand for a white-eye to perch on; ⌥-click
/// throws a handful of petals.
final class Sakura {
    unowned let world: World
    var active = false
    private var nextGust: Float = 12
    private var gustT: Float = -1
    private var gustAmp: Float = 0
    private var clock: Float = 0
    /// The sprig in hand: where the pointer holds it, and its sway.
    private(set) var sprig: (grip: V2, ang: Float, angV: Float)?
    private var lastGrip: V2?

    init(world: World) { self.world = world }

    func reset() { gustT = -1; world.gust = 0; sprig = nil; lastGrip = nil; nextGust = clock + 12 }

    /// Where a bird stands on the sprig (its feet).
    var perch: V2? {
        guard let s = sprig else { return nil }
        return s.grip + rot(V2(18, 4.6) * Sakura.scale, s.ang)
    }
    static let scale: Float = 1.25

    /// Same turn as festiveRot in the shader.
    private func rot(_ v: V2, _ a: Float) -> V2 { V2(v.x * cos(a) + v.y * sin(a), -v.x * sin(a) + v.y * cos(a)) }

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        guard active else { if world.gust != 0 { world.gust = 0 }; sprig = nil; return }
        // Gusts: a swell of wind that lifts petals off the heaps and sends a flurry across.
        if gustT < 0 && clock > nextGust {
            gustT = 0
            gustAmp = rng.r(150, 230) * rng.sign()
            nextGust = clock + rng.r(22, 40)
        }
        if gustT >= 0 {
            gustT += dt
            let u = gustT / 3.4
            world.gust = gustAmp * sin(min(u, 1) * .pi)
            if u < 0.7 { flurry(dt) }
            if u >= 1 { gustT = -1; world.gust = 0 }
        }
        if held {
            var s = sprig ?? (pointer, 0.1, 0)
            let v = (pointer - (lastGrip ?? pointer)) / max(dt, 1e-3)
            // The sprig lags and swings against the hand's motion.
            s.angV += (-v.x * 0.0009 - (s.ang - 0.1) * 30 - s.angV * 5) * dt
            s.ang = clampf(s.ang + s.angV * dt, -0.6, 0.7)
            s.grip = pointer
            sprig = s
            lastGrip = pointer
        } else { sprig = nil; lastGrip = nil }
    }

    /// Petals torn from the upwind edge and from the heaps.
    private func flurry(_ dt: Float) {
        let n = Int(rng.r(0, 1) < dt * 40 ? 2 : 0)
        guard n > 0 else { return }
        let fromLeft = gustAmp > 0
        for _ in 0..<n {
            let y = rng.r(world.minY, world.maxY - 60)
            let x = fromLeft ? world.minX - 20 : world.maxX + 20
            world.scatter(V2(x, y), v: V2(gustAmp * rng.r(1.2, 2.0), rng.r(-40, 20)), kind: 4, size: rng.r(4.5, 7.5))
        }
        for s in world.surfaces where s.alive {
            guard s.n > 4, rng.chance(dt * 3) else { continue }
            let x = s.x0 + rng.r(0, Float(s.n))
            guard let i = s.cell(x), s.vis[i] != 0, s.h[i] > 0.6 else { continue }
            s.h[i] = max(s.h[i] - 0.5, 0)
            world.scatter(V2(x, s.topAt(x) - 2), v: V2(gustAmp * rng.r(0.6, 1.1), rng.r(-90, -30)), kind: 4, size: rng.r(4.5, 7))
        }
    }

    /// ⌥-click: a handful of petals thrown into the air.
    func toss(at p: V2) {
        for _ in 0..<34 {
            let a = rng.r(-.pi, 0), sp = rng.r(60, 260)
            world.scatter(p + V2(rng.r(-6, 6), rng.r(-6, 6)), v: V2(cos(a) * sp, sin(a) * sp * 0.8 - 40), kind: 4, size: rng.r(4.5, 7.5))
        }
        world.cast.startleBirds(at: p)
    }

    func emit(glass: inout [SpriteGPU], fade: Float) {
        guard active, let s = sprig else { return }
        glass.append(SpriteGPU(a: V4(s.grip.x, s.grip.y, Sakura.scale, fade), b: V4(SK.sprig.rawValue, s.ang, 0, 0), c: .zero))
    }
}

/// A sprig of cherry blossom (20), held at its base.
let sakuraShaderSource = #"""

float4 blossomF(float2 p, float R, float rot, float aa) {
    float2 q = rot2(p, rot);
    float r = length(q);
    float a = atan2(q.y, q.x);
    float sector = 6.2831853 / 5.0;
    float pa = fmod(a + 31.415926, sector) - sector * 0.5;
    float2 pq = float2(cos(pa), sin(pa)) * r;
    float petal = length((pq - float2(R * 0.55, 0)) / float2(0.5, 0.4)) - R * 1.0;
    petal = petal * 0.4;
    petal = max(petal, -(length(pq - float2(R * 1.08, 0)) - R * 0.14));
    float4 acc = float4(0);
    float3 col = mix(float3(0.96, 0.64, 0.74), float3(1.0, 0.95, 0.96), smoothstep(R * 0.15, R * 0.85, r));
    col *= 0.94 + 0.06 * cos(pa * 18.0);
    over(acc, col, cover(petal, aa));
    over(acc, float3(0.86, 0.36, 0.5), cover(r - R * 0.24, aa));
    for (int i = 0; i < 7; i++) {
        float sa = float(i) * 0.8976 + 0.3;
        float2 tip = float2(cos(sa), sin(sa)) * R * 0.42;
        float hb;
        over(acc, float3(0.95, 0.62, 0.7), cover(sdSeg(q, float2(0), tip, hb) - 0.14, aa));
        over(acc, float3(1.0, 0.86, 0.42), cover(length(q - tip) - 0.36, aa));
    }
    return acc;
}

float4 sprigF(SpOut in, float aa) {
    float2 p = in.local / in.a.z;
    aa /= in.a.z;
    float4 acc = float4(0);
    float3 bark = float3(0.36, 0.24, 0.19);
    float hb;
    // The main twig runs out level where a bird can stand (x 12…26), then bends down to the blossoms.
    float twig = sdSeg(p, float2(0, 0), float2(9, 5), hb) - mix(1.5, 1.25, hb);
    twig = min(twig, sdSeg(p, float2(9, 5), float2(27, 5.6), hb) - mix(1.25, 1.0, hb));
    twig = min(twig, sdSeg(p, float2(27, 5.6), float2(40, 9.5), hb) - mix(1.0, 0.5, hb));
    twig = min(twig, sdSeg(p, float2(8, 4.6), float2(12, 14), hb) - mix(0.9, 0.55, hb));
    float3 bc = bark * (0.85 + 0.3 * saturate((5.0 - p.y) * 0.25));
    over(acc, bc, cover(twig, aa));
    over(acc, bark * 0.7, cover(length(p - float2(18.5, 5.1)) - 0.9, aa) * 0.6);
    // Leaves just opening, a bud
    float leaf = length(rot2(p - float2(30.0, 3.0), -0.6) / float2(2.9, 1.1)) - 1.0;
    over(acc, float3(0.52, 0.66, 0.3), cover(leaf * 1.1, aa));
    float bud = length((p - float2(42.5, 10.2)) / float2(1.6, 1.15)) - 1.0;
    over(acc, float3(0.92, 0.46, 0.6), cover(bud * 1.2, aa));
    float4 b;
    b = blossomF(p - float2(36.0, 12.0), 5.2, 0.3, aa);  acc = b + acc * (1.0 - b.a);
    b = blossomF(p - float2(41.0, 6.5), 4.4, 1.1, aa);   acc = b + acc * (1.0 - b.a);
    b = blossomF(p - float2(12.5, 15.5), 5.0, 0.7, aa);  acc = b + acc * (1.0 - b.a);
    b = blossomF(p - float2(2.5, 6.5), 3.6, 2.0, aa);    acc = b + acc * (1.0 - b.a);
    return acc * in.a.w;
}
"""#
