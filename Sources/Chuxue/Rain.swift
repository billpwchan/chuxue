import Foundation
import simd

/// 梅雨: rain in three depths that splashes on the Dock and the window tops, drops on the glass
/// that gather and run, teru teru bozu hung under the menu bar. ⌥-hold opens an umbrella over
/// the pointer (nothing gets wet beneath it); ⌥-click lets a few fireflies go.
final class Rain {
    struct Drop { var p: V2; var r: Float; var vy: Float = 0; var moving = false; var stall: Float = 0
                  var age: Float = 0; var life: Float; var trail: Float = 0; var wob: Float; var dead = false }
    struct Teru { var x: Float; var top: Float; var len: Float; var r: Float; var ang: Float; var av: Float = 0; var seed: Float }
    struct Firefly { var p: V2; var v: V2; var phase: Float; var age: Float = 0; var life: Float; var seed: Float }

    unowned let world: World
    var active = false
    private(set) var drops: [Drop] = []
    private(set) var terus: [Teru] = []
    private(set) var flies: [Firefly] = []
    private var layoutKey = ""
    private var clock: Float = 0
    private var spawnAcc: Float = 0
    private var dripAcc: Float = 0
    /// The umbrella over the pointer: rim centre, radius, height of the dome; and its tilt.
    private(set) var canopy: (x: Float, y: Float, r: Float, h: Float)?
    private var tilt: Float = 0
    private var lastPointer: V2?
    /// A heavier shower passes now and then, the first soon after the rain sets in: 0…1.
    private(set) var shower: Float = 0
    private var showerT: Float = -1
    private var showerAt: Float = 26

    static let shaft: Float = 50
    static let radius: Float = 40
    static let dome: Float = 15

    init(world: World) { self.world = world }

    func reset() {
        drops.removeAll(); flies.removeAll(); terus.removeAll(); layoutKey = ""; canopy = nil
        shower = 0; showerT = -1; showerAt = clock + 26
    }

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        guard active else { if !drops.isEmpty || !terus.isEmpty || !flies.isEmpty { reset() }; canopy = nil; return }
        layout()
        if showerT < 0 && clock > showerAt { showerT = 0; world.cast.frogChorus() }
        if showerT >= 0 {
            showerT += dt
            let u = showerT / 24
            shower = pow(sin(min(u, 1) * .pi), 0.6)
            if u >= 1 { showerT = -1; shower = 0; showerAt = clock + rng.r(80, 150) }
        }
        swingTerus(dt)
        updateDrops(dt)
        updateFlies(dt)
        if held {
            let v = (pointer - (lastPointer ?? pointer)) / max(dt, 1e-3)
            tilt += (clampf(-v.x * 0.0006, -0.35, 0.35) - tilt) * min(dt * 6, 1)
            lastPointer = pointer
            let rimY = pointer.y - Rain.shaft + 6
            canopy = (pointer.x, rimY, Rain.radius, Rain.dome)
            // Water runs off the rim in drips.
            dripAcc += dt * 7
            while dripAcc > 1 {
                dripAcc -= 1
                let side: Float = rng.sign()
                let x = pointer.x + side * Rain.radius * rng.r(0.9, 1.0)
                world.scatter(V2(x, rimY + 2), v: V2(side * rng.r(5, 20), rng.r(60, 140)), kind: 8, size: rng.r(4, 7))
            }
        } else { canopy = nil; lastPointer = nil; tilt = 0 }
    }

    // MARK: Splashes

    func splash(_ p: V2, n: Int) {
        for _ in 0..<n {
            world.scatter(p + V2(rng.r(-1.5, 1.5), -0.5), v: V2(rng.r(-55, 55), -rng.r(80, 135)), kind: 8, size: rng.r(2.2, 3.6))
        }
    }

    // MARK: Drops on the glass

    private func updateDrops(_ dt: Float) {
        let area = world.desk.screens.reduce(Float(0)) { $0 + Float($1.width * $1.height) } / (1920 * 1080)
        spawnAcc += dt * (2.5 + 8 * Float(world.settings.amount)) * area * (1 + 2.5 * shower)
        while spawnAcc > 1 && drops.count < 360 {
            spawnAcc -= 1
            let u = rng.f()
            let r: Float = u < 0.7 ? rng.r(1.2, 2.6) : (u < 0.94 ? rng.r(2.8, 4.2) : rng.r(4.6, 7.0))
            drops.append(Drop(p: V2(rng.r(world.minX, world.maxX), rng.r(world.minY, world.maxY - 20)), r: r,
                              life: rng.r(18, 40), wob: rng.r(0, 6.28)))
        }
        if spawnAcc > 1 { spawnAcc = 0 }
        var trails: [Drop] = []
        for i in drops.indices {
            var d = drops[i]
            guard !d.dead else { continue }
            d.age += dt
            if !d.moving && d.r > 3.6 && rng.chance(dt * 0.3 * (d.r - 3.2)) { d.moving = true }
            if d.moving {
                if d.stall > 0 { d.stall -= dt; d.vy = 0 }
                else {
                    d.vy += (30 + 26 * d.r - d.vy) * min(dt * 3, 1)
                    let dy = d.vy * dt
                    d.p.y += dy
                    d.p.x += noise1(d.age * 1.6 + d.wob * 10) * dt * 26
                    d.trail -= dy
                    if d.trail < 0 {
                        // Beads left behind, unevenly, a little to either side
                        d.trail = rng.r(6, 20)
                        trails.append(Drop(p: d.p - V2(rng.r(-0.9, 0.9), d.r * rng.r(0.8, 1.3)), r: max(d.r * rng.r(0.1, 0.3), 0.55),
                                           life: rng.r(2.5, 7), wob: 0))
                        d.r *= 0.985
                    }
                    if rng.chance(dt * 0.7) { d.stall = rng.r(0.1, 0.6) }
                    if d.r < 3.0 { d.moving = false }
                    // Gather up what it runs into.
                    for j in drops.indices where j != i && !drops[j].dead && !drops[j].moving {
                        let q = drops[j]
                        if abs(q.p.x - d.p.x) < d.r + q.r && abs(q.p.y - d.p.y) < d.r + q.r,
                           simd_distance(q.p, d.p) < d.r + q.r * 0.6 {
                            d.r = cbrt(d.r * d.r * d.r + q.r * q.r * q.r)
                            drops[j].dead = true
                        }
                    }
                }
                d.life = max(d.life, d.age + 5)
            }
            if d.p.y - d.r > world.maxY || d.age > d.life { d.dead = true }
            drops[i] = d
        }
        drops.removeAll { $0.dead }
        drops.append(contentsOf: trails.prefix(max(0, 420 - drops.count)))
    }

    // MARK: Teru teru bozu

    private func layout() {
        let key = world.desk.screens.map { "\($0)" }.joined()
        guard key != layoutKey else { return }
        layoutKey = key
        terus.removeAll()
        for (i, s) in world.desk.screens.enumerated() {
            let top = i < world.desk.menuBarBottom.count ? Float(world.desk.menuBarBottom[i]) : Float(s.minY) + 25
            for f in [Float(0.1), 0.86] {
                terus.append(Teru(x: Float(s.minX) + Float(s.width) * f + rng.r(-20, 20), top: top, len: rng.r(22, 48),
                                  r: rng.r(9, 10.5), ang: rng.r(-0.05, 0.05), seed: rng.f()))
            }
        }
    }

    private func swingTerus(_ dt: Float) {
        for i in terus.indices {
            var t = terus[i]
            let L = t.len + t.r * 2
            let push = (world.wind * 0.004 + noise1(clock * 0.4 + t.seed * 9) * 0.07) * (30 / L)
            t.av += (-9.8 * 60 / L * sin(t.ang) + push * 40 - t.av * 1.2) * dt
            t.ang += t.av * dt
            terus[i] = t
        }
    }

    // MARK: Fireflies

    func fireflies(at p: V2) {
        for _ in 0..<6 where flies.count < 24 {
            let a = rng.r(0, 6.28)
            flies.append(Firefly(p: p + V2(cos(a), sin(a)) * rng.r(2, 8), v: V2(cos(a), sin(a)) * rng.r(10, 30),
                                 phase: rng.r(0, 6.28), life: rng.r(28, 45), seed: rng.r(0, 50)))
        }
    }

    private func updateFlies(_ dt: Float) {
        for i in flies.indices {
            var f = flies[i]
            f.age += dt
            let steer = V2(noise1(clock * 0.5 + f.seed), noise1(clock * 0.5 + f.seed + 17)) * 40
            f.v += (steer - f.v * 0.6) * dt
            if f.p.y > world.maxY - 60 { f.v.y -= 30 * dt }
            if f.p.y < world.minY + 60 { f.v.y += 30 * dt }
            f.p += f.v * dt
            flies[i] = f
        }
        flies.removeAll { $0.age > $0.life || $0.p.x < world.minX - 40 || $0.p.x > world.maxX + 40 }
    }

    func eatFirefly(near p: V2, within r: Float) -> Bool {
        guard let i = flies.firstIndex(where: { simd_distance($0.p, p) < r }) else { return false }
        flies.remove(at: i)
        return true
    }

    /// The firefly nearest to a point, and how brightly it is glowing.
    func nearestFly(_ p: V2) -> V2? { flies.min { simd_distance($0.p, p) < simd_distance($1.p, p) }?.p }

    private func glow(_ f: Firefly) -> Float {
        let b = pow(max(sin(f.phase + clock * 2.4), 0), 3)
        return (0.12 + 0.88 * b) * min(f.age / 0.6, 1) * min((f.life - f.age) / 2, 1)
    }

    // MARK: Emit

    func emit(sky: inout [SpriteGPU], front: inout [SpriteGPU], glass: inout [SpriteGPU], fade: Float) {
        guard active else { return }
        world.skyVeil(&sky, alpha: (0.42 + 0.18 * shower) * fade, zenith: V3(0.12, 0.15, 0.19))
        for t in terus {
            sky.append(SpriteGPU(a: V4(t.x, t.top, t.r, fade), b: V4(SK.teru.rawValue, t.ang, t.seed, t.len), c: .zero))
        }
        for f in flies {
            let g = glow(f) * fade
            front.append(sprite(.glow, f.p, r: 26, a: g * 0.8, w: 1, c: V4(0.62, 1.0, 0.25, 1)))
            front.append(sprite(.glow, f.p, r: 5, a: g * 1.4, w: 1, c: V4(0.9, 1.0, 0.5, 1)))
            front.append(sprite(.ball, f.p, r: 1.4, a: (0.35 + 0.65 * g) * fade, w: 0, c: V4(0.95, 1.0, 0.7, 1)))
        }
        for d in drops {
            let a = min(d.age / 0.25, 1) * min((d.life - d.age) / 2.5, 1)
            let elong: Float = d.moving && d.stall <= 0 ? min(d.vy / 240, 0.35) : 0
            glass.append(SpriteGPU(a: V4(d.p.x, d.p.y, d.r, a * fade), b: V4(SK.drop.rawValue, 0, elong, 0), c: .zero))
        }
        if let c = canopy {
            glass.append(SpriteGPU(a: V4(c.x, c.y + Rain.shaft - 6, 1, fade), b: V4(SK.umbrella.rawValue, tilt, 0, 0), c: .zero))
        }
    }
}

/// A drop on the glass (21), a teru teru bozu (22), a janome umbrella (23).
let rainShaderSource = #"""

float4 dropF(SpOut in, float aa) {
    float2 p = in.local;
    float R = in.a.z;
    float el = in.b.z;
    // A bead of water: rounder at the bottom, drawn out above while it runs
    float2 q = float2(p.x, p.y < 0.0 ? p.y / (1.0 + el * 2.0) : p.y);
    float r = length(q) / R;
    float d = (r - 1.0) * R;
    float inside = cover(d, aa);
    float4 acc = float4(0);
    float bottom = saturate(q.y / R);
    float rim = smoothstep(0.5, 1.0, r);
    // Water bends the light: a pale body, a darker rim up top, light gathered at the bottom
    float a = inside * (0.1 + 0.32 * rim * (1.0 - 0.6 * bottom));
    acc = float4(float3(0.0) , a);
    over(acc, float3(0.85, 0.9, 1.0), inside * 0.1);
    float cres = inside * smoothstep(0.45, 0.92, r) * smoothstep(0.0, 0.75, bottom);
    over(acc, float3(1.0), cres * 0.55);
    float hl = 1.0 - smoothstep(0.0, R * 0.26 + 0.35, length(q - float2(-0.3, -0.36) * R));
    over(acc, float3(1.0), hl * inside);
    // a faint shadow just below
    float sh = (1.0 - smoothstep(0.0, R * 0.5, length((p - float2(0.0, R * 0.9)) / float2(1.0, 0.45)) - R * 0.5)) * (1.0 - inside);
    acc += float4(0, 0, 0, sh * 0.08);
    return acc * in.a.w;
}

float4 teruF(SpOut in, float aa) {
    float2 p = in.local;              // y down from where the string is tied under the menu bar
    float R = in.a.z, len = in.b.w;
    float4 acc = float4(0);
    float hb;
    over(acc, float3(0.85, 0.82, 0.78), cover(sdSeg(p, float2(0, 0), float2(0, len), hb) - 0.35, aa));
    float3 cloth = float3(0.97, 0.97, 0.95);
    float2 hc = float2(0, len + R);
    // The skirt: gathered at the neck, flaring to a wavy hem
    float y0 = len + R * 1.75, y1 = len + R * 3.6;
    float t = saturate((p.y - y0) / (y1 - y0));
    float halfW = mix(R * 0.35, R * 1.2, sqrt(t));
    float hem = y1 + 0.9 * sin(p.x / R * 7.0);
    float skirt = max(abs(p.x) - halfW, max(y0 - p.y, p.y - hem));
    float3 sc = cloth * (0.82 + 0.18 * saturate(0.6 - p.x / (halfW + 0.01) * 0.5));
    sc *= 0.93 + 0.07 * cos(p.x / max(halfW, 0.5) * 9.0);
    over(acc, sc, cover(skirt, aa));
    // Head
    float head = length(p - hc) - R;
    float2 n = (p - hc) / R;
    float3 hcol = cloth * (0.8 + 0.22 * saturate(0.5 - n.x * 0.5 - n.y * 0.4));
    over(acc, hcol, cover(head, aa));
    // A red string tied at the neck
    float tie = max(abs(p.y - (len + R * 1.82)) - 0.7, abs(p.x) - R * 0.55);
    over(acc, float3(0.82, 0.12, 0.12), cover(tie, aa));
    over(acc, float3(0.82, 0.12, 0.12), cover(length((p - float2(R * 0.4, len + R * 2.0)) / float2(1.2, 0.8)) - 1.0, aa));
    // A face drawn in ink
    float3 ink = float3(0.15, 0.13, 0.14);
    for (int i = -1; i <= 1; i += 2) over(acc, ink, cover(length(p - hc - float2(i * R * 0.36, -R * 0.08)) - R * 0.1, aa));
    float2 mc = hc + float2(0, R * 0.12);
    float sm = max(abs(length(p - mc) - R * 0.32) - 0.35, -(p.y - mc.y) + R * 0.05);
    over(acc, ink, cover(sm, aa));
    over(acc, float3(0.98, 0.6, 0.62), cover(length((p - hc - float2(R * 0.55, R * 0.25)) / float2(1.3, 0.8)) - R * 0.14, aa) * 0.5);
    over(acc, float3(0.98, 0.6, 0.62), cover(length((p - hc - float2(-R * 0.55, R * 0.25)) / float2(1.3, 0.8)) - R * 0.14, aa) * 0.5);
    return acc * in.a.w;
}

float4 umbrellaF(SpOut in, float aa) {
    float2 p = in.local;                  // the hand is at the origin, y down
    float R = 40.0, H = 15.0, rimY = -50.0 + 6.0;
    float4 acc = float4(0);
    float hb;
    // Shaft and grip
    float shaft = sdSeg(p, float2(0, 0), float2(0, rimY - H), hb) - 0.9;
    over(acc, float3(0.78, 0.62, 0.4), cover(shaft, aa));
    float grip = sdSeg(p, float2(0, 2), float2(0, -11), hb) - 1.5;
    over(acc, float3(0.25, 0.14, 0.1) * (0.85 + 0.25 * step(0.5, fract(p.y * 0.7))), cover(grip, aa));
    // Canopy: oiled paper over bamboo ribs, a white ring (janome) round the middle
    float k = p.x / R;
    float top = rimY - H * (1.0 - k * k);
    float scal = 1.6 * abs(sin(k * 3.14159 * 2.5));
    float bot = rimY + 1.5 - scal;
    float canopy = max(abs(p.x) - R, max(top - p.y, p.y - bot));
    float3 red = float3(0.72, 0.1, 0.12);
    float ring = abs(abs(k) - 0.62) - 0.1;
    float3 col = mix(red, float3(0.96, 0.94, 0.9), (1.0 - smoothstep(0.0, 0.015, ring)) * 0.95);
    col *= 0.78 + 0.3 * saturate(0.6 - k * 0.6) * saturate((p.y - top) / (H * 0.6) + 0.4);
    float ribs = abs(fract((asin(clamp(k, -1.0, 1.0)) / 3.14159 + 0.5) * 9.0) - 0.5);
    col *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.06, ribs));
    over(acc, col, cover(canopy, aa));
    // The underside lip and the rib ends
    float lip = max(abs(p.x) - R, abs(p.y - bot + 0.6) - 0.6);
    over(acc, red * 0.45, cover(lip, aa));
    over(acc, float3(0.2, 0.12, 0.1), cover(length(p - float2(0, rimY - H - 1.5)) - 1.6, aa));
    return acc * in.a.w;
}
"""#
