import Foundation
import simd

/// 七夕: night falls and the Milky Way comes out across the sky, Vega on one bank and Altair on
/// the other. Magpies live on the Dock. Hold ⌥ and they fly up to make the bridge, more
/// coming in from far off, and when it is whole the two stars cross it and meet in the middle.
/// A bamboo stands at the end of the Dock hung with paper wishes; ⌥-click hangs another.
final class Qixi {
    struct Bird { var p: V2; var from: V2; var ctrl: V2; var t: Float = 0; var dur: Float; var delay: Float
                  var slot: Int; var seed: Float; var bodyR: Float; var leaving = false; var flap: Float = 0; var side: Float = 1 }
    struct Strip { var hook: Int; var len: Float; var ang: Float; var av: Float = 0; var color: Float; var wish: String; var age: Float = 0 }
    struct Spark { var p: V2; var v: V2; var life: Float; var maxLife: Float }

    unowned let world: World
    var active = false
    private var clock: Float = 0
    private(set) var night: Float = 0
    private var heldFor: Float = 0
    private(set) var bridgeOn = false
    static let slotCount = 13
    /// Resident magpies that have taken a place in the bridge: id → slot.
    private(set) var claims: [Int: Int] = [:]
    private(set) var birds: [Bird] = []
    private var spawnAt: Float = -1
    private var meet: Float = -1
    private var together: Float = 0
    private var sparks: [Spark] = []
    private var strips: [Strip] = []
    private var sway: Float = 0, swayV: Float = 0
    private var nextWish = 0

    /// Where the stars are in the Milky Way picture (Resources/milkyway.jpg, galactic l 100°…−30°, b ±30°).
    static let vegaUV = V2(0.2503, 0.1786), altairUV = V2(0.4017, 0.6486)
    /// The ends of the bamboo's branches, where wishes hang (local, y down from its foot; matches sasaF).
    /// Filled in this order, so the first few hang clear of each other.
    static let hooks: [V2] = [V2(-34, -98), V2(30, -112), V2(-14, -150), V2(52, -86), V2(-58, -82), V2(14, -158),
                              V2(-44, -142), V2(40, -148), V2(8, -122), V2(-24, -120), V2(62, -124), V2(-64, -118)]
    static let wishes = ["心想事成", "平安喜乐", "岁岁平安", "万事胜意", "得偿所愿", "花好月圆", "早日相见", "前程似锦", "喜乐常安", "天天开心", "金榜题名", "身体健康"]
    static let wishesTC = ["心想事成", "平安喜樂", "歲歲平安", "萬事勝意", "得償所願", "花好月圓", "早日相見", "前程似錦", "喜樂常安", "天天開心", "金榜題名", "身體健康"]

    init(world: World) { self.world = world }

    func reset() {
        night = 0; heldFor = 0; bridgeOn = false; claims.removeAll(); birds.removeAll(); meet = -1; together = 0
        sparks.removeAll(); strips.removeAll(); sway = 0; swayV = 0
    }

    // MARK: The sky

    /// The band of the Milky Way: centre, size, and turn (festiveRot convention). The picture is
    /// turned so the two stars lie nearly level, the river running up between them, and it is
    /// placed where the windows hide the least of the stars and the bridge.
    private var layout: (c: V2, w: Float, h: Float, ang: Float)?
    private var layoutFor: CGRect = .zero
    static let turn: Float = 0.78

    var band: (c: V2, w: Float, h: Float, ang: Float)? {
        guard let s = world.desk.screens.first else { return nil }
        if layout == nil || layoutFor != s { layout = place(on: s); layoutFor = s }
        return layout
    }

    private func bandFor(_ s: CGRect, mid target: V2) -> (c: V2, w: Float, h: Float, ang: Float) {
        let w = Float(s.width) * 1.2, h = w / 2.167
        let mid = (Qixi.vegaUV + Qixi.altairUV) * 0.5
        let c = target - rot(V2((mid.x - 0.5) * w, (mid.y - 0.5) * h), Qixi.turn)
        return (c, w, h, Qixi.turn)
    }

    private func place(on s: CGRect) -> (c: V2, w: Float, h: Float, ang: Float) {
        let wins = world.gOcc.dropFirst(world.desk.dock == nil ? 0 : 1)
        func hidden(_ p: V2) -> Bool { wins.contains { p.x >= $0.x && p.x <= $0.x + $0.z && p.y >= $0.y && p.y <= $0.y + $0.w } }
        let top = Float(world.desk.menuBarBottom.first ?? 30)
        var best: (Float, V2) = (.infinity, V2(Float(s.midX), Float(s.minY) + Float(s.height) * 0.2))
        for fx in stride(from: Float(0.3), through: 0.7, by: 0.05) {
            for fy in stride(from: Float(0.13), through: 0.34, by: 0.03) {
                let m = V2(Float(s.minX) + Float(s.width) * fx, Float(s.minY) + Float(s.height) * fy)
                let b = bandFor(s, mid: m)
                let pt = { (uv: V2) in b.c + self.rot(V2((uv.x - 0.5) * b.w, (uv.y - 0.5) * b.h), b.ang) }
                let v = pt(Qixi.vegaUV), a = pt(Qixi.altairUV)
                let peak = bridgeArch(a, v, 0.5)
                if peak.y < top + 50 || min(v.x, a.x) < Float(s.minX) + 40 || max(v.x, a.x) > Float(s.maxX) - 40 { continue }
                var cost = (hidden(v) ? 4 : 0) + (hidden(a) ? 4 : 0) as Float
                for i in 0...8 { if hidden(bridgeArch(a, v, Float(i) / 8)) { cost += 1 } }
                cost += abs(fx - 0.5) * 1.5 + fy * 2
                if cost < best.0 { best = (cost, m) }
            }
        }
        return bandFor(s, mid: best.1)
    }

    private func bridgeArch(_ a: V2, _ v: V2, _ t: Float) -> V2 {
        let d = v - a, n = simd_length(d)
        var perp = V2(-d.y, d.x) / max(n, 1)
        if perp.y > 0 { perp = -perp }
        let c = (a + v) * 0.5 + perp * n * 0.42
        return (1 - t) * (1 - t) * a + 2 * (1 - t) * t * c + t * t * v
    }

    private func rot(_ v: V2, _ a: Float) -> V2 { V2(v.x * cos(a) + v.y * sin(a), -v.x * sin(a) + v.y * cos(a)) }

    func skyPoint(_ uv: V2) -> V2? {
        guard let b = band else { return nil }
        return b.c + rot(V2((uv.x - 0.5) * b.w, (uv.y - 0.5) * b.h), b.ang)
    }
    var vega: V2? { skyPoint(Qixi.vegaUV) }
    var altair: V2? { skyPoint(Qixi.altairUV) }

    /// A point along the bridge, 0 at Altair, 1 at Vega: an arch bowed up over the river.
    func arch(_ t: Float) -> V2? {
        guard let a = altair, let v = vega else { return nil }
        return bridgeArch(a, v, t)
    }

    func slotT(_ i: Int) -> Float { 0.06 + 0.88 * Float(i) / Float(Qixi.slotCount - 1) }

    func slotPoint(_ i: Int) -> V2? {
        guard let p = arch(slotT(i)) else { return nil }
        return p + V2(0, sin(clock * 1.6 + Float(i) * 0.7) * 1.3)
    }
    /// The turn of a bird holding its place: its body along the arch (figure lean, counter-clockwise).
    func slotAngle(_ i: Int) -> Float {
        guard let p0 = arch(slotT(i) - 0.01), let p1 = arch(slotT(i) + 0.01) else { return 0 }
        var d = p1 - p0
        if d.x < 0 { d = -d }
        return atan2(-d.y, d.x)
    }
    /// Each half of the bridge faces the middle: arch(0) is Altair's end.
    func slotSide(_ i: Int) -> Float {
        guard let a = altair, let v = vega else { return 1 }
        let towardVega: Float = v.x > a.x ? 1 : -1
        return slotT(i) < 0.5 ? towardVega : -towardVega
    }

    // MARK: The bridge

    /// A resident magpie asks for a place: the free slot nearest to it.
    func claim(_ id: Int, near p: V2) -> Int? {
        guard bridgeOn else { return nil }
        if let s = claims[id] { return s }
        let taken = Set(claims.values).union(birds.filter { !$0.leaving }.map { $0.slot })
        let free = (0..<Qixi.slotCount).filter { !taken.contains($0) }
        guard let s = free.min(by: { simd_distance(slotPoint($0) ?? p, p) < simd_distance(slotPoint($1) ?? p, p) }) else { return nil }
        claims[id] = s
        return s
    }
    func slot(of id: Int) -> V2? { claims[id].flatMap { slotPoint($0) } }
    func side(of id: Int) -> Float { claims[id].map { slotSide($0) } ?? 1 }
    func angle(of id: Int) -> Float { claims[id].map { slotAngle($0) } ?? 0 }

    func update(_ dt: Float, pointer: V2, held: Bool) {
        clock += dt
        guard active else { if night > 0 || !strips.isEmpty { reset() }; return }
        if night < 0.05 { layout = nil }
        night = min(night + dt / 8, 1)
        layoutStrips()
        swingStrips(dt, pointer: pointer)
        heldFor = held ? heldFor + dt : 0
        let want = heldFor > 0.4 && night > 0.6
        if want && !bridgeOn { bridgeOn = true; spawnAt = clock + 0.15; meet = -1; together = 0 }
        if !want && bridgeOn {
            bridgeOn = false; claims.removeAll(); meet = -1
            for i in birds.indices { leave(&birds[i]) }
        }
        if bridgeOn && spawnAt > 0 && clock > spawnAt {
            spawnAt = -1
            // Those from the Dock have chosen; the rest come in from far off on either side.
            let taken = Set(claims.values)
            let free = (0..<Qixi.slotCount).filter { !taken.contains($0) }.shuffled()
            for (k, i) in free.enumerated() {
                guard let to = slotPoint(i), let s = world.desk.screens.first else { continue }
                let left = to.x < Float(s.midX) ? rng.chance(0.8) : rng.chance(0.2)
                let from = V2(left ? Float(s.minX) - 60 : Float(s.maxX) + 60, Float(s.minY) + Float(s.height) * rng.r(0.05, 0.45))
                let ctrl = (from + to) * 0.5 + V2(0, -rng.r(60, 140))
                birds.append(Bird(p: from, from: from, ctrl: ctrl, dur: rng.r(1.4, 2.2), delay: Float(k) * 0.2 + rng.r(0, 0.25),
                                  slot: i, seed: rng.r(0, 50), bodyR: rng.r(6.2, 6.8)))
            }
        }
        for i in birds.indices { flyBird(&birds[i], dt) }
        birds.removeAll { $0.leaving && $0.t >= $0.dur }
        // Whole: every place held. Then the two of them cross.
        if bridgeOn && meet < 0 && spawnAt < 0 {
            let arrivedExtras = birds.filter { !$0.leaving && $0.t >= $0.dur }.count
            let perched = world.cast.men.filter { $0.species == .magpie && $0.act == .perch && claims[$0.id] != nil }.count
            if arrivedExtras + perched >= Qixi.slotCount { meet = 0 }
        }
        if meet >= 0 {
            let was = meet
            meet += dt / 3.4
            if was < 1 && meet >= 1, let m = arch(0.5) {
                together = 0
                for _ in 0..<26 {
                    let a = rng.r(0, 6.28), sp = rng.r(20, 90)
                    sparks.append(Spark(p: m + V2(0, -24), v: V2(cos(a) * sp, sin(a) * sp - 30), life: 0, maxLife: rng.r(1.2, 2.4)))
                }
            }
            if meet >= 1 { together += dt }
        }
        for i in sparks.indices { sparks[i].life += dt; sparks[i].p += sparks[i].v * dt; sparks[i].v *= max(0, 1 - dt * 1.4); sparks[i].v.y += 8 * dt }
        sparks.removeAll { $0.life > $0.maxLife }
    }

    private func flyBird(_ b: inout Bird, _ dt: Float) {
        if b.delay > 0 { b.delay -= dt; return }
        b.t = min(b.t + dt, b.dur)
        let u = b.t / b.dur
        let to: V2
        if b.leaving {
            to = b.from
            let e = u * u
            let c2 = (b.ctrl + to) * 0.5 + V2(0, -60)
            b.p = (1 - e) * (1 - e) * b.ctrl + 2 * (1 - e) * e * c2 + e * e * to
        } else {
            to = slotPoint(b.slot) ?? b.p
            let e = 1 - (1 - u) * (1 - u)
            b.p = (1 - e) * (1 - e) * b.from + 2 * (1 - e) * e * b.ctrl + e * e * to
        }
        let arrived = !b.leaving && u >= 1
        b.flap = arrived ? 0.55 + 0.22 * sin(clock * 2.2 + b.seed) : b.flap + dt * 40
        b.side = arrived ? slotSide(b.slot) : ((to.x - b.p.x) >= 0 ? 1 : -1)
    }

    private func leave(_ b: inout Bird) {
        guard !b.leaving, let s = world.desk.screens.first else { return }
        b.leaving = true
        b.delay = rng.r(0, 0.4)
        b.ctrl = b.p
        let right = b.p.x > Float(s.midX)
        b.from = V2(right ? Float(s.maxX) + 80 : Float(s.minX) - 80, b.p.y - rng.r(80, 200))
        b.t = 0; b.dur = rng.r(1.3, 2.0)
    }

    // MARK: Wishes on the bamboo

    private var bambooBase: V2? {
        guard let s = world.stage, s.n > 200 else { return nil }
        return V2(s.x1 - 34, s.y + 1)
    }

    private func hookWorld(_ i: Int) -> V2? {
        guard let b = bambooBase else { return nil }
        return b + rot(Qixi.hooks[i], sway)
    }

    private func layoutStrips() {
        guard strips.isEmpty, bambooBase != nil else { return }
        for i in 0..<5 { addStrip(hook: i) }
    }

    private func addStrip(hook: Int) {
        let list = Lang.current == .hant ? Qixi.wishesTC : Qixi.wishes
        let wish = list[nextWish % list.count]
        nextWish += 1 + rng.i(2)
        strips.append(Strip(hook: hook, len: rng.r(44, 52), ang: rng.r(-0.1, 0.1), color: Float(strips.count % 5), wish: wish))
    }

    /// ⌥-click: one more wish hung on the bamboo.
    func hangWish() {
        guard bambooBase != nil else { return }
        let used = Set(strips.map { $0.hook })
        if let free = (0..<Qixi.hooks.count).first(where: { !used.contains($0) }) { addStrip(hook: free) }
        else if !strips.isEmpty { let h = strips.removeFirst().hook; addStrip(hook: h) }
        if let i = strips.indices.last { strips[i].av = rng.r(-1.6, 1.6) }
        swayV += 0.6
    }

    private func swingStrips(_ dt: Float, pointer: V2) {
        // The bamboo leans with the wind and with a hand brushing past it.
        var push = world.wind * 0.0004 + noise1(clock * 0.3) * 0.02
        if let b = bambooBase, abs(pointer.x - b.x) < 50, pointer.y < b.y, pointer.y > b.y - 160 { push += clampf(world.cursorV.x * 0.00005, -0.06, 0.06) }
        swayV += (-sway * 18 + push * 18 - swayV * 2.4) * dt
        sway += swayV * dt
        for i in strips.indices {
            var s = strips[i]
            s.age += dt
            let gust = world.wind * 0.003 + noise1(clock * 0.7 + Float(i) * 3.1) * 0.25 - swayV * 0.4
            s.av += (-9.8 * 60 / s.len * sin(s.ang) + gust * 8 - s.av * 1.8) * dt
            s.ang += s.av * dt
            strips[i] = s
        }
    }

    // MARK: Emit

    func emit(sky: inout [SpriteGPU], front: inout [SpriteGPU], figures: inout [FigureGPU], labels: inout [LabelDraw], fade: Float) {
        guard active, let b = band else { return }
        let n = smoothf(night)
        for s in world.desk.screens {
            sky.append(SpriteGPU(a: V4(Float(s.minX), Float(s.minY), 0, 0.5 * n * fade), b: V4(SK.veil.rawValue, 0.02, 0.03, 0.09),
                                 c: V4(Float(s.width), Float(s.height), 0, 0)))
        }
        if let s = world.desk.screens.first {
            let y0 = Float(s.minY) + Float(s.height) * 0.36, y1 = Float(s.minY) + Float(s.height) * 0.7
            sky.append(SpriteGPU(a: V4(b.c.x, b.c.y, 1, n * fade), b: V4(SK.milkyway.rawValue, b.ang, 0, 0), c: V4(b.w, b.h, y0, y1)))
        }
        // The two stars, and the two of them crossing
        let apart = meet < 0 ? 1 : max(0, 1 - meet * 3)
        for (p, c, ph) in [(vega, V4(0.75, 0.86, 1, 1), Float(0)), (altair, V4(1, 0.9, 0.72, 1), Float(2.1))] {
            guard let p else { continue }
            let tw = 0.8 + 0.2 * sin(clock * 1.7 + ph)
            sky.append(sprite(.glow, p, r: 14, a: 0.55 * tw * n * fade * (0.5 + 0.5 * apart), w: 1, c: c))
            sky.append(sprite(.star, p, r: 5.5 * tw, a: 0.9 * n * fade * (0.5 + 0.5 * apart), rot: 0.2, c: V4(c.x, c.y, c.z, 1)))
        }
        let names = smoothf(clampf((night - 0.7) / 0.3, 0, 1)) * (meet < 0 ? 1 : max(0, 1 - meet * 2))
        if names > 0.01, let v = vega, let a = altair {
            let zh = Lang.current != .en
            for (p, t) in [(v, L("织女", "織女", "the Weaver")), (a, L("牛郎", "牛郎", "the Cowherd"))] {
                let spec: LabelSpec = zh ? .calligraphy(t, size: 40) : .serif(t, size: 40)
                var d = LabelDraw(spec: spec, center: p + V2(0, 21), height: zh ? 13 : 12, tint: V4(0.86, 0.89, 1, 0.6 * names * fade))
                d.sky = true
                labels.append(d)
            }
        }
        if meet >= 0 {
            let k = min(meet, 1)
            let e = k * k * (3 - 2 * k)
            let orbit = V2(cos(together * 1.3), sin(together * 1.3) * 0.5) * 5 * min(together, 1)
            if let a = arch(e * 0.5), let v = arch(1 - e * 0.5) {
                let pa = (meet >= 1 ? (arch(0.5) ?? a) + orbit : a) + V2(0, -24)
                let pv = (meet >= 1 ? (arch(0.5) ?? v) - orbit : v) + V2(0, -24)
                for (p, c) in [(pa, V4(1, 0.82, 0.55, 1)), (pv, V4(0.62, 0.8, 1, 1))] {
                    front.append(sprite(.glow, p, r: 20, a: 0.6 * fade, w: 1, c: c))
                    front.append(sprite(.glow, p, r: 3.6, a: 1.0 * fade, w: 1, c: V4(1, 1, 1, 1)))
                }
                if meet >= 1, let m = arch(0.5) {
                    let bloom = exp(-together * 0.9)
                    front.append(sprite(.glow, m + V2(0, -24), r: 46 + 40 * (1 - bloom), a: (0.14 + 0.34 * bloom) * fade, w: 1, c: V4(1, 0.72, 0.78, 1)))
                }
            }
        }
        for s in sparks {
            let k = 1 - s.life / s.maxLife
            front.append(sprite(.star, s.p, r: 2.4 * k + 0.6, a: k * fade, rot: s.life * 2, c: V4(1, 0.92, 0.8, 1)))
        }
        for bd in birds where bd.delay <= 0 {
            let u = bd.t / bd.dur
            let k = bd.leaving ? max(0, 1 - u * 4) : smoothf(clampf((u - 0.72) / 0.28, 0, 1))
            figures.append(FigureGPU(
                f0: V4(bd.p.x, bd.p.y, Snowman.K, fade),
                f1: V4(0, 1, slotAngle(bd.slot) * k, 0),
                f2: V4(0, bd.flap, 1, 0),
                f3: V4(0, 0, 0, bd.side),
                f4: V4(0, Species.magpie.rawValue.f, 0, 0),
                f5: V4(bd.seed, 0, 0, 1),
                f6: V4(bd.bodyR, bd.bodyR * 0.62, 0, 0),
                f7: .zero))
        }
        // The bamboo and its wishes
        if let base = bambooBase {
            front.append(SpriteGPU(a: V4(base.x, base.y, 1, fade), b: V4(SK.sasa.rawValue, sway, 0, 0), c: .zero))
            for s in strips {
                guard let h = hookWorld(s.hook) else { continue }
                let grow = min(s.age / 0.4, 1)
                let len = s.len * grow
                front.append(SpriteGPU(a: V4(h.x, h.y, len, fade), b: V4(SK.tanzaku.rawValue, s.ang, s.color, 0), c: .zero))
                let mid = h + V2(sin(s.ang), cos(s.ang)) * (len * 0.5 + 5)
                labels.append(LabelDraw(spec: .calligraphy(s.wish, size: 48, vertical: true), center: mid, height: len * 0.8,
                                        rot: -s.ang, tint: V4(0.12, 0.1, 0.12, 0.88 * fade * grow)))
            }
        }
    }
}

extension Int { var f: Float { Float(self) } }

/// The Milky Way (28), a bamboo branch (29), a paper wish (30).
let qixiShaderSource = #"""

float4 milkyWayF(SpOut in, float aa, texture2d<float> tex) {
    float2 size = in.c.xy;
    float2 uv = in.local / size + 0.5;
    if (any(uv < 0.0) || any(uv > 1.0)) return float4(0);
    constexpr sampler sm(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float3 c = tex.get_width() > 1 ? tex.sample(sm, uv).rgb : float3(0.0);
    // Feather the picture's edges into the night, and lift the band a little
    float f = smoothstep(0.0, 0.12, uv.x) * smoothstep(1.0, 0.88, uv.x) * smoothstep(0.0, 0.2, uv.y) * smoothstep(1.0, 0.8, uv.y);
    // Sky only: gone before the horizon of most pictures
    float wy = in.a.y - in.local.x * sin(in.b.y) + in.local.y * cos(in.b.y);
    f *= 1.0 - smoothstep(in.c.z, in.c.w, wy);
    c = c * 1.25;
    // Added to the sky rather than laid over it
    return float4(c * f * in.a.w, 0.0);
}

constant float2 sasaHooks[12] = { float2(-34, -98), float2(30, -112), float2(-14, -150), float2(52, -86), float2(-58, -82), float2(14, -158),
                                  float2(-44, -142), float2(40, -148), float2(8, -122), float2(-24, -120), float2(62, -124), float2(-64, -118) };

// One bamboo leaf from base b along d: lanceolate, a touch of droop. Returns distance; t is the position along it.
float sasaLeaf(float2 p, float2 b, float2 d, float L, float W, thread float &t, thread float &c) {
    float2 n = float2(-d.y, d.x);
    float s = dot(p - b, d);
    c = dot(p - b, n);
    t = saturate(s / L);
    c -= 0.05 * L * t * t * sign(d.x + 1e-3);     // the tip droops
    float w = W * pow(sin(3.14159 * pow(t, 0.55)), 0.8) + 0.15;
    return max(abs(c) - w * 0.5, max(-s, s - L));
}

float4 sasaF(SpOut in, float aa) {
    float2 p = in.local;              // the foot of the stalk, y down
    float4 acc = float4(0);
    float hb;
    float3 culm = float3(0.42, 0.6, 0.26);
    float H = 190.0;
    float2 top = float2(-6.0, -H);
    // Stalk, tapering, with a node every so often
    float stalk = sdSeg(p, float2(0, 0), top, hb) - mix(2.7, 1.1, hb);
    float sx = (p.x - mix(0.0, top.x, hb)) / mix(2.7, 1.1, hb);
    float3 sc = culm * (0.75 + 0.4 * saturate(1.0 - abs(sx - 0.25)));
    float node = 1.0 - smoothstep(0.0, 0.01, abs(fract(hb * 8.0 + 0.3) - 0.5) - 0.488);
    sc = mix(sc, culm * 0.55, node);
    // Branches to every hook
    float br = 1e5;
    for (int i = 0; i < 12; i++) {
        float2 h = sasaHooks[i];
        float2 root = float2(top.x * (-h.y / H), h.y + 18.0);
        br = min(br, sdSeg(p, root, h, hb) - mix(0.85, 0.45, hb));
    }
    // Sprays of leaves at the hooks and a tuft at the top
    float lv = 1e5, lt = 0.0, lc = 0.0, li = 0.0;
    for (int i = 0; i < 13; i++) {
        float2 h = i < 12 ? sasaHooks[i] : top;
        float side = i < 12 ? sign(h.x) : 1.0;
        int nl = i < 12 ? 5 : 7;
        for (int j = 0; j < 7; j++) {
            if (j >= nl) break;
            float hsh = fract(sin(float(i * 7 + j) * 12.9898) * 43758.5453);
            float a = i < 12 ? (-0.55 + float(j) * 0.46 + hsh * 0.25) : (-2.6 + float(j) * 0.62 + hsh * 0.2);
            float2 d = float2(cos(a) * side, sin(a));
            float L = (i < 12 ? 17.0 : 15.0) + hsh * 6.0;
            float t, c;
            float dl = sasaLeaf(p, h + d * 1.2, d, L, 4.2 + hsh * 0.8, t, c);
            if (dl < lv) { lv = dl; lt = t; lc = c; li = hsh; }
        }
    }
    over(acc, culm * 0.72, cover(br, aa));
    over(acc, sc, cover(stalk, aa));
    float3 leaf = mix(float3(0.22, 0.46, 0.18), float3(0.36, 0.58, 0.22), li);
    leaf *= 0.82 + 0.3 * lt;
    leaf *= 0.92 + 0.14 * saturate(lc / 2.0 + 0.5);
    leaf = mix(leaf, leaf * 1.3, smoothstep(0.35, 0.0, abs(lc)) * (1.0 - lt) * 0.5);   // the midrib
    over(acc, leaf, cover(lv, aa));
    return acc * in.a.w;
}

constant float3 tanzakuColors[5] = { float3(0.86, 0.22, 0.24), float3(0.2, 0.42, 0.78), float3(0.96, 0.8, 0.26), float3(0.97, 0.96, 0.92), float3(0.58, 0.32, 0.68) };

float4 tanzakuF(SpOut in, float aa) {
    float2 p = in.local;              // the hook, y down along the hanging strip
    float L = in.a.z;
    int ci = clamp(int(in.b.z + 0.5), 0, 4);
    float4 acc = float4(0);
    float hb;
    over(acc, float3(0.9, 0.86, 0.78), cover(sdSeg(p, float2(0, 0), float2(0, 4.0), hb) - 0.3, aa));
    float W = 6.2;
    float strip = max(abs(p.x) - W, max(4.0 - p.y, p.y - (4.0 + L)));
    float3 c = tanzakuColors[ci];
    c *= 0.9 + 0.12 * saturate(0.5 - p.x / W * 0.5);
    c *= 0.97 + 0.03 * sin(p.y * 1.7 + p.x * 0.4);
    over(acc, c, cover(strip, aa));
    over(acc, float3(0.2, 0.15, 0.12), cover(length(p - float2(0, 5.6)) - 0.6, aa) * 0.6);
    return acc * in.a.w;
}
"""#
