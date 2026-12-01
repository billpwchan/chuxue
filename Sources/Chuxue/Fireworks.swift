import Foundation
import simd

/// One burning star. Immutable once spawned: the vertex shader solves its flight in closed form
/// (linear drag k, gravity g), so the CPU only writes it at the burst.
/// a: p0.xy, v0.xy   b: t0, life, k, g   c: rgb, brightness   d: rgb after the change, change at (0…1)
/// e: tail seconds, glitter, strobe Hz, seed
struct StarGPU { var a: V4; var b: V4; var c: V4; var d: V4; var e: V4 }

/// Shell types, named the way Japanese makers name them.
enum Shell: CaseIterable {
    case botan      // 牡丹: a sphere of stars without tails
    case kiku       // 菊: the same sphere, every star drawing a tail
    case yanagi     // 柳: long-burning gold that droops like willow
    case kamuro     // 冠: heavy glittering gold that hangs and falls slowly
    case henka      // 変化菊: a kiku that changes colour, with a pistil of another colour inside
    case ring       // 型物: a tilted ring
    case palm       // a few thick comets
    case crossette  // stars that split in four at the end
    case senrin     // 千輪: many small bursts at once
    case strobe     // 点滅: silver that blinks as it falls
}

final class Fireworks {
    struct Light { var p: V2; var col: V3; var t0: Double; var peak: Float; var radius: Float }
    struct Rising {
        var from: V2; var to: V2; var t0: Double; var dur: Double; var shell: Shell; var size: Float; var col: Int; var col2: Int
        /// A 尺玉: a slow climb with a whistle tail, then the whole sky.
        var shaku = false
        /// A 型物: stars thrown out to these offsets from the burst.
        var shape: [V2]? = nil
        var call: String? = nil
        var sparkDebt: Float = 0
    }
    struct Event { var at: Double; var run: () -> Void }
    struct Smoke { var p: V2; var v: V2; var r: Float; var t0: Double; var life: Float; var a: Float; var front = false }

    unowned let world: World
    private(set) var clock: Double = 0
    var stars: [StarGPU] = []
    private var rising: [Rising] = []
    private var events: [Event] = []
    private(set) var lights: [Light] = []
    private var smoke: [Smoke] = []
    private var nextShow: Double = 1.0
    private var program: [(wait: Double, act: () -> Void)] = []
    var active = false
    var autoShow = true
    /// Another scene has a show on (跨年): darken the sky and keep the shells going.
    var showing = false

    init(world: World) { self.world = world }

    // Strontium red, calcium orange, charcoal gold, sodium yellow, barium green, copper blue,
    // strontium + copper purple, magnesium silver, and the peach-pink Japanese makers love.
    static let palette: [V3] = [
        V3(1.0, 0.16, 0.07), V3(1.0, 0.42, 0.1), V3(1.0, 0.64, 0.26), V3(1.0, 0.84, 0.36),
        V3(0.32, 0.95, 0.36), V3(0.26, 0.46, 1.0), V3(0.72, 0.32, 1.0), V3(0.86, 0.9, 1.0), V3(1.0, 0.5, 0.62),
    ]
    static let gold = V3(1.0, 0.62, 0.24)

    func reset() {
        stars.removeAll(); rising.removeAll(); events.removeAll(); lights.removeAll(); smoke.removeAll(); program.removeAll()
        clock = 0; nextShow = 1.0; hand = nil; trails.removeAll(); hushUntil = 0
        lastShaku = 0; lastKata = 0; forced = ProcessInfo.processInfo.environment["CHUXUE_FW_ACT"]
    }

    // MARK: Update

    func update(_ dt: Float) {
        guard active || showing || !stars.isEmpty || !rising.isEmpty || !smoke.isEmpty || senko != nil else { return }
        clock += Double(dt)
        if active && autoShow && world.fade > 0.5 && dusk > 0.6 { runShow() }

        var i = 0
        while i < rising.count {
            let r = rising[i]
            if clock - r.t0 >= r.dur {
                if let shape = r.shape { shapeBurst(at: r.to, offsets: shape, col: r.col, col2: r.col2, call: r.call) }
                else if r.shaku { shakuBurst(at: r.to, col: r.col, col2: r.col2) }
                else { burst(r.shell, at: r.to, size: r.size, col: r.col, col2: r.col2) }
                rising.swapAt(i, rising.count - 1); rising.removeLast()
            } else {
                if r.shaku {
                    // 昇り曲導: the climb sheds a glittering tail and whistles.
                    rising[i].sparkDebt += 70 * dt
                    let head = Fireworks.riseAt(r, Float((clock - r.t0) / r.dur))
                    while rising[i].sparkDebt >= 1 {
                        rising[i].sparkDebt -= 1
                        addStar(p: head, v: V2(rng.r(-18, 18), rng.r(10, 50)), life: rng.r(0.5, 0.9), k: 2.4, g: 50,
                                col: V3(1.0, 0.72, 0.38), b: 0.7, tail: 0.04, glitter: 0.7, cool: true)
                    }
                }
                i += 1
            }
        }
        trails.removeAll { clock - $0.t0 > 1.6 }
        events.sort { $0.at < $1.at }
        while let e = events.first, e.at <= clock { events.removeFirst(); e.run() }

        let now = Float(clock)
        stars.removeAll { now - $0.b.x > $0.b.y }
        lights.removeAll { clock - $0.t0 > 4 }
        for k in smoke.indices {
            smoke[k].p += (smoke[k].v + V2(world.wind * 0.25, 0)) * dt
            smoke[k].r += dt * 3.5
        }
        smoke.removeAll { Float(clock - $0.t0) > $0.life }
    }

    /// A festival programme: single shells to open, a starmine now and then, a big one to make
    /// the crowd shout, and quiet in between.
    private func runShow() {
        guard clock >= hushUntil else { return }
        // While someone is playing, the show steps back to a few shells and saves its set pieces.
        let playing = clock - handAt < 6
        // The first 尺玉 comes about 40 s in, the first 型物 about 20 s in, then every minute or two.
        if lastShaku == 0 { lastShaku = clock - 45; lastKata = clock - 60 }
        if let f = forced, clock > 2 {
            forced = nil
            program.removeAll(); nextShow = clock
            if f == "shaku" { lastShaku = -1e9 } else if f == "kata" { lastKata = -1e9 }
        }
        if program.isEmpty && clock >= nextShow && !playing {
            if clock - lastShaku > shakuGap {
                lastShaku = clock; shakuGap = Double(rng.r(75, 110))
                // The crowd goes quiet, then one shell takes the sky.
                program.append((2.6, {}))
                program.append((1, { [unowned self] in
                    guard let s = self.sky else { return }
                    let p = V2(Float(s.midX) + rng.r(-0.12, 0.12) * Float(s.width), Float(s.minY) + Float(s.height) * rng.r(0.3, 0.36))
                    self.shakudama(at: p, byHand: false)
                }))
                return
            }
            if clock - lastKata > kataGap {
                lastKata = clock; kataGap = Double(rng.r(70, 120))
                // Shapes need clean air: let the last shells burn out first.
                program.append((2.8, {}))
                for (k, kind) in Kata.allCases.shuffled().prefix(3).enumerated() {
                    program.append((k == 2 ? 5 : 2.4, { [unowned self] in self.launchKata(kind) }))
                }
                return
            }
        }
        if !program.isEmpty {
            if clock >= nextShow {
                let step = program.removeFirst()
                step.act()
                nextShow = clock + step.wait
            }
            return
        }
        guard clock >= nextShow else { return }
        if playing {
            program.append((rng.r(3.5, 6).d, { [unowned self] in self.launchRandom(size: rng.r(0.55, 0.8), quick: false) }))
            return
        }
        let roll = rng.f()
        if roll < 0.16 {
            for k in 0..<Int(rng.r(7, 13)) {
                program.append((rng.r(0.12, 0.38).d, { [unowned self] in self.launchRandom(size: rng.r(0.45, 0.75), quick: true) }))
                if k % 4 == 3 { program.append((0.2, { [unowned self] in self.fan() })) }
            }
            program.append((rng.r(4, 7).d, {}))
        } else if roll < 0.26 {
            program.append((rng.r(5.5, 8).d, { [unowned self] in self.launchRandom(size: rng.r(1.25, 1.5), quick: false, shell: [.kiku, .kamuro, .henka].randomElement()!) }))
        } else if roll < 0.32, world.desk.windows.contains(where: { $0.rect.width > 300 }) {
            program.append((rng.r(4, 6).d, { [unowned self] in self.niagara() }))
        } else {
            program.append((rng.r(1.6, 4.2).d, { [unowned self] in self.launchRandom(size: rng.r(0.65, 1.05), quick: false) }))
        }
    }

    private var hushUntil: Double = 0
    /// The last moment the hand pressed, drew or held a sparkler.
    private var handAt: Double = -100
    private var lastShaku: Double = 0
    private var lastKata: Double = 0
    private var shakuGap: Double = 90
    private var kataGap: Double = 80
    private var forced: String? = ProcessInfo.processInfo.environment["CHUXUE_FW_ACT"]

    // MARK: Launching

    private var sky: CGRect? { world.desk.screens.first }

    func launchRandom(size: Float, quick: Bool, shell: Shell? = nil) {
        guard let s = sky else { return }
        let x = Float(s.minX) + Float(s.width) * rng.r(0.12, 0.88)
        let topY = Float(s.minY) + Float(s.height) * rng.r(0.16, quick ? 0.42 : 0.34)
        let pick = shell ?? [.botan, .kiku, .kiku, .yanagi, .henka, .ring, .palm, .crossette, .senrin, .strobe, .kiku, .botan].randomElement()!
        launch(pick, to: V2(x + rng.r(-40, 40), topY), size: size)
    }

    /// Fires from below the screen to burst at `to`. `size` 1 is a 5-go shell on this sky.
    func launch(_ shell: Shell, to: V2, size: Float, arriveIn: Double? = nil) {
        guard let s = sky else { return }
        let from = V2(to.x + rng.r(-30, 30), Float(s.maxY) + 30)
        let dur = arriveIn ?? Double(clampf((from.y - to.y) / Float(s.height) * 2.1, 0.7, 2.4)) * Double(0.85 + 0.25 * size)
        let c = Int.random(in: 0..<Fireworks.palette.count)
        var c2 = Int.random(in: 0..<Fireworks.palette.count)
        if c2 == c { c2 = (c + 3) % Fireworks.palette.count }
        rising.append(Rising(from: from, to: to, t0: clock, dur: dur, shell: shell, size: size, col: c, col2: c2))
        world.sound?.launch(x: from.x, size: size)
    }

    /// 尺玉: the show holds its breath, a slow whistling climb, then a double-pistil chrysanthemum
    /// that takes the whole sky.
    func shakudama(at p: V2, byHand: Bool) {
        guard let s = sky else { return }
        hushUntil = clock + 7
        program.removeAll()
        let from = V2(p.x + rng.r(-12, 12), Float(s.maxY) + 30)
        let c = Int.random(in: 0..<Fireworks.palette.count)
        rising.append(Rising(from: from, to: p, t0: clock, dur: 2.5, shell: .kiku, size: 2, col: c, col2: (c + 4) % Fireworks.palette.count, shaku: true))
        world.sound?.launch(x: from.x, size: 2.2)
    }

    private func shakuBurst(at p: V2, col: Int, col2: Int) {
        guard let s = sky else { return }
        let R = Float(min(s.width, s.height)) * 0.4
        let k: Float = 2.2, v = R * k
        let c1 = Fireworks.palette[col], c2 = Fireworks.palette[col2], c3 = Fireworks.palette[(col2 + 3) % Fireworks.palette.count]
        // The outer petals hang, turn gold and droop for a few seconds, the way a 尺玉 holds the sky.
        sphere(p, n: 520, speed: v, k: k, g: 26, life: (4.2, 5.2), col: c1, col2: Fireworks.gold, change: 0.42, tail: 0.6, glitter: 0.35, bright: 1.15)
        sphere(p, n: 170, speed: v * 0.56, k: k, g: 28, life: (2.2, 2.7), col: c2, tail: 0.2, bright: 1.05)
        sphere(p, n: 80, speed: v * 0.3, k: k, g: 26, life: (1.8, 2.2), col: c3, tail: 0.08, bright: 1.1)
        lights.append(Light(p: p, col: c1 * 0.5 + V3(0.5, 0.5, 0.5), t0: clock, peak: 1.5, radius: R * 2.4))
        for _ in 0..<12 {
            smoke.append(Smoke(p: p + V2(rng.r(-R, R), rng.r(-R, R)) * 0.5, v: V2(rng.r(-4, 4), rng.r(-6, 2)), r: R * rng.r(0.25, 0.45),
                               t0: clock, life: rng.r(12, 18), a: rng.r(0.05, 0.08)))
        }
        world.sound?.boom(at: p, size: 2.4, crackle: true)
        lastBurst = (p, clock)
        world.cast.cheer(call: L("哇！", "嘩！", "Whoa!"))
    }

    /// 型物: shapes the makers pack into a shell, opening at whatever angle the shell turned to.
    enum Kata: CaseIterable { case heart, smile, saturn, star }

    func launchKata(_ kind: Kata) {
        guard let s = sky else { return }
        let R = Float(min(s.width, s.height)) * rng.r(0.13, 0.16)
        var pts: [V2] = []
        var call = ""
        switch kind {
        case .heart:
            for i in 0..<64 {
                let t = Float(i) / 64 * 6.2832
                pts.append(V2(16 * pow(sin(t), 3), -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))) * (R / 16))
            }
            call = L("爱心！", "愛心！", "A heart!")
        case .smile:
            for i in 0..<48 { let a = Float(i) / 48 * 6.2832; pts.append(V2(cos(a), sin(a)) * R) }
            for e in [V2(-0.36, -0.28), V2(0.36, -0.28)] { for j in 0..<6 { let a = Float(j) / 6 * 6.2832; pts.append((e + V2(cos(a), sin(a)) * 0.07) * R) } }
            for j in 0..<14 { let a = 0.5 + Float(j) / 13 * 2.14; pts.append(V2(cos(a), sin(a)) * R * 0.55) }
            call = L("笑脸！", "笑臉！", "A smiley!")
        case .saturn:
            for d in sphereDirs(60) { pts.append(V2(d.x, d.y) * R * 0.55) }
            for j in 0..<56 { let a = Float(j) / 56 * 6.2832; pts.append(V2(cos(a), sin(a) * 0.28) * R * 1.15) }
            call = L("土星！", "土星！", "Saturn!")
        case .star:
            let corners = (0..<10).map { j -> V2 in let a = -1.5708 + Float(j) * 0.6283; return V2(cos(a), sin(a)) * R * (j % 2 == 0 ? 1 : 0.42) }
            for j in 0..<10 { let a = corners[j], b = corners[(j + 1) % 10]; for q in 0..<7 { pts.append(mix(a, b, t: Float(q) / 7)) } }
            call = L("星星！", "星星！", "A star!")
        }
        let turn = rng.r(-0.45, 0.45)
        pts = pts.map { V2($0.x * cos(turn) - $0.y * sin(turn), $0.x * sin(turn) + $0.y * cos(turn)) }
        let to = V2(Float(s.minX) + Float(s.width) * rng.r(0.22, 0.78), Float(s.minY) + Float(s.height) * rng.r(0.22, 0.34))
        launchShape(pts, to: to, call: call)
    }

    private func launchShape(_ offsets: [V2], to: V2, call: String?, dur: Double = 1.5) {
        guard let s = sky else { return }
        let c = Int.random(in: 0..<Fireworks.palette.count)
        rising.append(Rising(from: V2(to.x + rng.r(-20, 20), Float(s.maxY) + 30), to: to, t0: clock, dur: dur, shell: .botan, size: 1,
                             col: c, col2: (c + 2) % Fireworks.palette.count, shape: offsets, call: call))
        world.sound?.launch(x: to.x, size: 1)
    }

    private func shapeBurst(at p: V2, offsets: [V2], col: Int, col2: Int, call: String?) {
        let c1 = Fireworks.palette[col], c2 = Fireworks.palette[col2]
        // Drag k carries each star to p + offset and lets it hang there before it droops.
        let k: Float = 4.4
        var extent: Float = 40
        for o in offsets {
            extent = max(extent, simd_length(o))
            let j = V2(rng.r(-1.2, 1.2), rng.r(-1.2, 1.2))
            addStar(p: p, v: (o + j) * k, life: rng.r(2.2, 2.7), k: k, g: 12, col: c1, col2: c2, change: 0.6, b: 1.3, tail: 0.16, glitter: 0.2)
        }
        sphere(p, n: 12, speed: 60, k: 3, g: 20, life: (0.18, 0.32), col: V3(1, 0.86, 0.6), tail: 0.05, bright: 0.5)
        lights.append(Light(p: p, col: c1 * 0.6 + V3(0.4, 0.4, 0.4), t0: clock, peak: 1.0, radius: extent * 2))
        for _ in 0..<5 {
            smoke.append(Smoke(p: p + V2(rng.r(-1, 1), rng.r(-1, 1)) * extent * 0.5, v: V2(rng.r(-4, 4), rng.r(-6, 2)), r: extent * rng.r(0.3, 0.5),
                               t0: clock, life: rng.r(9, 14), a: rng.r(0.05, 0.08)))
        }
        world.sound?.boom(at: p, size: 1, crackle: false)
        lastBurst = (p, clock)
        if let call { world.cast.cheer(call: call) }
    }

    // MARK: The hand

    /// A press in play mode: held still it charges a shell, dragged it draws one.
    struct Hand { var start: V2; var t0: Double; var path: [V2]; var drawing = false; var head: V2 }
    private(set) var hand: Hand?
    private var wasDown = false
    private var trails: [(path: [V2], t0: Double)] = []
    private var handDebt: Float = 0
    /// What the hand has done, for the desktop hints.
    private(set) var byHand = (shells: 0, charged: 0, big: 0, drawn: 0)
    static let fullCharge: Float = 2.2

    func charge(_ h: Hand) -> Float { smoothstepf(0.18, Fireworks.fullCharge, Float(clock - h.t0)) }

    func handTick(_ dt: Float, pointer: V2, play: Bool, down: Bool) {
        defer { wasDown = down }
        if down && !wasDown && play {
            hand = Hand(start: pointer, t0: clock, path: [pointer], head: pointer)
            handAt = clock
            // A set piece already under way gives the sky back.
            if !program.isEmpty && clock >= hushUntil { program.removeAll(); nextShow = clock + 2.5 }
            return
        }
        guard var h = hand else { return }
        if down && play {
            handAt = clock
            h.head = pointer
            if !h.drawing && simd_distance(pointer, h.start) > 16 { h.drawing = true }
            if h.drawing, let last = h.path.last, simd_distance(last, pointer) >= 4, h.path.count < 600 { h.path.append(pointer) }
            if h.drawing {
                // Writing with a sparkler: the nib throws sparks.
                handDebt += 40 * dt
                while handDebt >= 1 {
                    handDebt -= 1
                    let a = rng.r(0, 6.283)
                    addStar(p: pointer, v: V2(cos(a), sin(a)) * rng.r(30, 90), life: rng.r(0.2, 0.4), k: 5, g: 90,
                            col: V3(1, 0.8, 0.5), b: 0.9, tail: 0.06, cool: true, hand: true)
                }
            } else {
                // Charging: sparks stream in from a widening ring and gather at the point.
                let c = charge(h)
                handDebt += (16 + 54 * c) * dt
                while handDebt >= 1 {
                    handDebt -= 1
                    let a = rng.r(0, 6.283)
                    let from = h.start + V2(cos(a), sin(a)) * rng.r(24, 34 + 62 * c)
                    let life = rng.r(0.3, 0.45), k: Float = 0.8
                    let v = (h.start - from) * (k / (1 - exp(-k * life)))
                    addStar(p: from, v: v, life: life, k: k, g: 0, col: V3(1, 0.7, 0.36), b: 0.7 + 0.25 * c, tail: 0.12, cool: true, hand: true)
                }
                if Int((clock - h.t0) * 4) != Int((clock - h.t0 - Double(dt)) * 4) { world.sound?.crackle(x: h.start.x, n: 1 + Int(c * 3)) }
            }
            hand = h
            return
        }
        hand = nil
        if h.drawing {
            let len = zip(h.path, h.path.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
            guard len > 60 else { return }
            byHand.drawn += 1
            byHand.shells += 1
            let pts = Fireworks.resample(h.path, n: Int(clampf(len / 6, 24, 260)))
            let c = pts.reduce(V2(0, 0), +) / Float(pts.count)
            trails.append((h.path, clock))
            let calls = [L("好美！", "好美！", "Pretty!"), L("再来一个！", "再來一個！", "Again!"), L("哇！", "嘩！", "Whoa!")]
            launchShape(pts.map { $0 - c }, to: c, call: calls[byHand.drawn % calls.count], dur: 1.2)
            return
        }
        let c = charge(h)
        byHand.shells += 1
        if c >= 0.4 { byHand.charged += 1 }
        if c >= 0.98 {
            byHand.big += 1
            shakudama(at: h.start, byHand: true)
            return
        }
        let small: [Shell] = [.botan, .kiku, .ring, .crossette, .strobe, .palm]
        let big: [Shell] = [.kiku, .henka, .kamuro, .yanagi, .senrin]
        launch((c < 0.4 ? small : big).randomElement()!, to: h.start, size: 0.62 + c * 0.95 + rng.r(0, 0.1))
    }

    static func resample(_ path: [V2], n: Int) -> [V2] {
        guard path.count > 1 else { return path }
        var acc: [Float] = [0]
        for (a, b) in zip(path, path.dropFirst()) { acc.append(acc.last! + simd_distance(a, b)) }
        let total = acc.last!
        var out: [V2] = []
        var j = 0
        for i in 0..<n {
            let d = total * Float(i) / Float(max(n - 1, 1))
            while j < acc.count - 2 && acc[j + 1] < d { j += 1 }
            let seg = max(acc[j + 1] - acc[j], 0.001)
            out.append(mix(path[j], path[j + 1], t: clampf((d - acc[j]) / seg, 0, 1)))
        }
        return out
    }

    static func riseAt(_ r: Rising, _ u: Float) -> V2 {
        let e = 1 - (1 - u) * (1 - u)
        return mix(r.from, r.to, t: e) + V2(sin(u * 9 + r.from.x) * 1.5, 0)
    }

    /// Where the kids look while a 尺玉 climbs.
    var climbing: V2? {
        rising.first(where: { $0.shaku }).map { Fireworks.riseAt($0, Float((clock - $0.t0) / $0.dur)) }
    }

    /// Each point lets go a heavy gold star that hangs and falls, like the end of a kamuro.
    func goldRain(_ pts: [V2]) {
        for p in pts {
            addStar(p: p, v: V2(rng.r(-14, 14), rng.r(-24, 6)), life: rng.r(2.6, 3.8), k: 1.5, g: 46, col: V3(1.0, 0.72, 0.36),
                    b: 1.0, tail: 1.4, glitter: 0.8)
        }
        if let c = pts.first { lights.append(Light(p: c, col: Fireworks.gold, t0: clock, peak: 0.6, radius: 260)) }
        world.sound?.crackle(x: pts.first?.x ?? 0, n: 12)
    }

    /// A fan of comets fired from the Dock, as in a starmine.
    func fan() {
        guard let s = sky else { return }
        let base = world.desk.dock.map { V2(Float($0.midX), Float($0.minY)) } ?? V2(Float(s.midX), Float(s.maxY))
        let x0 = base.x + rng.r(-Float(s.width) * 0.3, Float(s.width) * 0.3)
        let n = Int(rng.r(5, 9))
        let col = Fireworks.palette[[2, 3, 7].randomElement()!]
        for k in 0..<n {
            let a = (Float(k) / Float(n - 1) - 0.5) * 1.1 + rng.r(-0.04, 0.04)
            let sp = Float(s.height) * rng.r(0.95, 1.15)
            let v = V2(sin(a), -cos(a)) * sp
            addStar(p: V2(x0, base.y + 4), v: v, life: rng.r(1.1, 1.5), k: 1.1, g: 220, col: col, b: 1.3, tail: 0.32, glitter: 0.6)
        }
        world.sound?.crackle(x: x0, n: 10)
    }

    /// ナイアガラ: a curtain of gold sparks pouring from the bottom edge of a window. It starts just
    /// below the edge, so windows in front of that one hide it as they would anything outside.
    func niagara() {
        guard let w = world.desk.windows.filter({ $0.rect.width > 300 }).randomElement() else { return }
        let y = Float(w.rect.maxY) + 1.5
        let x0 = Float(w.rect.minX) + 12, x1 = Float(w.rect.maxX) - 12
        let start = clock
        let dur = 7.0
        let n = Int((x1 - x0) / 11)
        let strand = (0..<n).map { _ in rng.r(0.5, 1.0) }
        var t = 0.0
        while t < dur {
            let ramp = Float(min(t / 0.8, 1, (dur - t) / 1.2))
            events.append(Event(at: start + t, run: { [unowned self] in
                for k in 0..<n where rng.chance(0.55 * ramp) {
                    let x = x0 + (Float(k) + rng.r(0.3, 0.7)) * (x1 - x0) / Float(n)
                    self.addStar(p: V2(x, y), v: V2(rng.r(-4, 4), rng.r(8, 28)), life: rng.r(1.6, 2.6), k: 0.9, g: 120,
                                 col: Fireworks.gold, b: 0.75 * strand[k], tail: 0.4, glitter: 0.9, cool: true)
                }
            }))
            t += 0.07
        }
        events.append(Event(at: start, run: { [unowned self] in self.world.sound?.crackle(x: (x0 + x1) / 2, n: 30) }))
        lights.append(Light(p: V2((x0 + x1) / 2, y + 60), col: Fireworks.gold, t0: start, peak: 0.5, radius: (x1 - x0) * 0.7))
    }

    // MARK: In your hand

    /// 線香花火, held from the pointer while ⌥ is down. It runs the way the real one does: a bead
    /// of molten paper-ash gathers (蕾), then bursts (牡丹), branches furiously (松葉), droops (柳),
    /// scatters its last sparks (散り菊) and drops. Let go of ⌥ and the bead falls.
    struct Senko { var t: Float = 0; var ball: V2; var v: V2 = .zero; var held = true; var dropY: Float = 0; var gone = false; var done = false }
    /// The bead fell or burned out under a held ⌥: the next one is lit after a breath.
    private var relightAt: Double = 0
    /// What the hand's sparkler has done, for the desktop hints.
    private(set) var senkoDone = 0
    private(set) var senko: Senko?
    private(set) var lastBurst: (p: V2, t: Double) = (.zero, -100)
    private var kidSenkos: [(hand: V2, ball: V2, t: Float)] = []
    private var kidDebt: Float = 0
    private var handLight: Light?
    private var kidLight: Light?
    private var sparkDebt: Float = 0

    func senkoTick(_ dt: Float, pointer: V2, held: Bool) {
        if !held { relightAt = 0 } else { handAt = clock }
        if held && clock >= relightAt && (senko == nil || senko!.gone) { senko = Senko(ball: pointer + V2(0, 34)) }
        guard var k = senko, !k.gone else { return }
        if !held { k.held = false }
        k.t += dt
        let anchor = pointer + V2(0, 4)
        if k.held && k.t >= 24 {
            // Burned all the way down: the bead goes dark on its paper; nothing falls.
            k.gone = true
            relightAt = clock + 1.6
        } else if k.held {
            // A bead on a 30-pt twist of paper: a damped pendulum under the pointer.
            let rest: Float = 30
            k.v += V2(0, 260) * dt
            k.v *= max(0, 1 - dt * 2.2)
            k.ball += k.v * dt
            let d = k.ball - anchor
            let len = simd_length(d)
            if len > rest {
                let n = d / len
                k.ball = anchor + n * rest
                let out = simd_dot(k.v, n)
                if out > 0 { k.v -= n * out }
            }
            // A jolt loses the bead. Carrying it only leans it; a flick swings it up past level.
            let swing = acos(clampf((k.ball.y - anchor.y) / max(simd_length(k.ball - anchor), 0.01), -1, 1))
            if swing > 1.75 && k.t > 1.4 && k.t < 22 && hand == nil {
                k.held = false
                world.cast.call(L("啊……", "啊……", "Aww…"), delay: 0.5)
            }
            if k.t >= 22 && !k.done {
                k.done = true
                senkoDone += 1
                world.cast.cheer(call: L("好稳！", "好穩！", "Steady!"))
            }
        } else {
            // It drops: a short fall, then gone.
            if k.dropY == 0 { k.dropY = k.ball.y; world.sound?.crackle(x: k.ball.x, n: 1) }
            k.v += V2(0, 900) * dt
            k.ball += k.v * dt
            if k.ball.y - k.dropY > 120 { k.gone = true; if held { relightAt = clock + 1.6 } }
        }

        // Spark rate through the phases.
        let t = k.t
        let rate: Float
        switch t {
        case ..<1.4: rate = 0
        case ..<3.0: rate = 6 + (t - 1.4) * 12          // 牡丹
        case ..<9.0: rate = 26                          // 松葉
        case ..<15: rate = 22 - (t - 9) * 2.6           // 柳
        case ..<22: rate = 3                            // 散り菊
        default: rate = 0
        }
        if k.held && k.dropY == 0 {
            sparkDebt += rate * dt
            while sparkDebt >= 1 {
                sparkDebt -= 1
                let phase: Float = t < 9 ? 0 : (t < 15 ? 1 : 2)
                spark(from: k.ball, depth: 0, phase: phase)
            }
            let glow = smoothstepf(0, 1.4, t) * (t > 22 ? max(0, 1 - (t - 22) / 2) : 1)
            handLight = Light(p: k.ball, col: V3(1, 0.55, 0.22), t0: clock, peak: 0.5 * glow * (0.8 + 0.4 * rng.f()), radius: 110)
            if Int(t * 3) != Int((t - dt) * 3), rate > 6 { world.sound?.crackle(x: k.ball.x, n: Int(rate / 8)) }
        }
        if !k.held || k.dropY != 0 { handLight = nil }
        senko = k
    }

    /// One spark of a sparkler, which may split when it dies. Phase 0 branches hard (松葉), phase 1
    /// droops long and thin (柳), phase 2 is a lone short spark (散り菊).
    /// A kid's own sparkler on the Dock: the same phases, a third of the reach.
    func kidSenko(hand: V2, ball: V2, t: Float, dt: Float) {
        kidSenkos.append((hand, ball, t))
        let rate: Float
        switch t {
        case ..<1.2: rate = 0
        case ..<2.5: rate = 10
        case ..<8: rate = 22
        case ..<12: rate = 16
        case ..<15: rate = 3
        default: rate = 0
        }
        kidDebt += rate * dt
        while kidDebt >= 1 {
            kidDebt -= 1
            spark(from: ball, depth: 0, phase: t < 8 ? 0 : (t < 12 ? 1 : 2), scale: 0.38)
        }
        if t > 1.2 && t < 15, Int(t * 2) != Int((t - dt) * 2) { world.sound?.crackle(x: ball.x, n: 2) }
    }

    private func spark(from p: V2, depth: Int, phase: Float, dir: Float? = nil, speed: Float? = nil, scale: Float = 1) {
        // Each spark draws its whole short path as a hair-thin line, the way the eye sees it.
        let a = dir ?? (phase == 1 ? rng.r(-2.9, -0.25) : rng.r(0, 6.283))
        let sp: Float, life: Float, k: Float, g: Float
        switch phase {
        case 0: sp = speed ?? rng.r(260, 420); life = rng.r(0.1, 0.17) * (depth == 0 ? 1 : 0.75); k = 7; g = 60
        case 1: sp = rng.r(150, 240); life = rng.r(0.35, 0.6); k = 3.2; g = 260
        default: sp = rng.r(200, 320); life = rng.r(0.08, 0.13); k = 7; g = 40
        }
        let v = V2(cos(a), sin(a)) * sp * (speed == nil ? scale : 1)
        // Kept below the tone curve's white so the needles stay gold hairlines, not white blobs.
        addStar(p: p, v: v, life: life, k: k, g: g * scale, col: V3(1.0, 0.74, 0.4), b: (depth == 0 ? 0.9 : 0.65) * (scale < 1 ? 0.8 : 1),
                tail: phase == 1 ? 0.22 : life, width: 0.6, cool: true, hand: true)
        guard phase == 0, depth < 2 else { return }
        let end = Fireworks.position(p, v, k, g, life * 0.92)
        let n = depth == 0 ? Int(rng.r(2, 4.99)) : Int(rng.r(2, 3.99))
        events.append(Event(at: clock + Double(life * 0.92), run: { [unowned self] in
            for _ in 0..<n {
                let da = a + rng.r(-0.8, 0.8)
                // Branches leave a little apart, so the node does not bloom into a blob.
                self.spark(from: end + V2(cos(da), sin(da)) * 1.2 * scale, depth: depth + 1, phase: 0, dir: da,
                           speed: sp * scale * rng.r(0.5, 0.75), scale: scale)
            }
        }))
    }

    func emitHand(_ front: inout [SpriteGPU], pointer: V2, fade: Float) {
        for ks in kidSenkos {
            let grow = smoothstepf(0, 1.2, ks.t) * (ks.t > 14 ? max(0, 1 - (ks.t - 14) / 1.5) : 1)
            front.append(SpriteGPU(a: V4(ks.hand.x, ks.hand.y, 0.4, 0.95 * fade), b: V4(SK.wire.rawValue, 0.42, 0.12, 0.14),
                                   c: V4(ks.ball.x, ks.ball.y, 0, 0)))
            guard grow > 0.01 else { continue }
            front.append(sprite(.glow, ks.ball, r: 14 * grow, a: 0.45 * grow * fade, w: 1, c: V4(1, 0.42, 0.12, 1)))
            front.append(sprite(.glow, ks.ball, r: 3.2 * grow, a: 0.95 * fade, w: 1, c: V4(1, 0.7, 0.35, 1)))
            front.append(sprite(.glow, ks.ball, r: 1.5 * grow, a: fade, w: 1, c: V4(1, 0.95, 0.8, 1)))
        }
        kidLight = kidSenkos.first.flatMap { ks in
            ks.t > 1.2 && ks.t < 15 ? Light(p: ks.ball, col: V3(1, 0.55, 0.22), t0: clock, peak: 0.35 * (0.8 + 0.4 * rng.f()), radius: 70) : nil
        }
        kidSenkos.removeAll(keepingCapacity: true)
        guard let k = senko, !k.gone else { return }
        let grow = smoothstepf(0, 1.4, k.t)
        let late: Float = k.t > 20 ? max(0.35, 1 - (k.t - 20) / 3) : 1
        let r = (1.2 + 2.4 * grow) * (k.t > 15 ? 1 - min((k.t - 15) / 10, 0.4) : 1)
        if k.dropY == 0 {
            front.append(SpriteGPU(a: V4(pointer.x, pointer.y + 4, 0.55, 0.95 * fade), b: V4(SK.wire.rawValue, 0.42, 0.12, 0.14),
                                   c: V4(k.ball.x, k.ball.y - r, 0, 0)))
        }
        if k.held && k.dropY == 0 { phaseName(k, fade: fade) }
        front.append(sprite(.glow, k.ball, r: r * 9 * late, a: 0.5 * grow * fade * late, w: 1, c: V4(1, 0.42, 0.12, 1)))
        front.append(sprite(.glow, k.ball, r: r * 2.4, a: 0.95 * fade, w: 1, c: V4(1, 0.62 * late + 0.2, 0.3 * late, 1)))
        front.append(sprite(.glow, k.ball, r: r * 1.1, a: fade, w: 1, c: V4(1, 0.95, 0.8, 1)))
    }

    /// A sparkler's four ages, named as it reaches each one: 牡丹, 松葉, 柳, 散り菊.
    private func phaseName(_ k: Senko, fade: Float) {
        // Each age throws its sparks a different distance; the name sits just past them.
        let phases: [(Float, Float, String, Float)] = [
            (1.4, 3.0, L("牡丹", "牡丹", "peony"), 44), (3.0, 9.0, L("松叶", "松葉", "pine needles"), 74),
            (9.0, 15, L("柳", "柳", "willow"), 54), (15, 22, L("散菊", "散菊", "falling chrysanthemum"), 34),
        ]
        guard let (t0, t1, name, reach) = phases.first(where: { k.t >= $0.0 && k.t < $0.1 }) else { return }
        let a = smoothstepf(t0, t0 + 0.6, k.t) * (1 - smoothstepf(t1 - 0.6, t1, k.t)) * 0.8 * fade
        let en = Lang.current == .en
        let spec: LabelSpec = en ? .serif(name, size: 34) : .calligraphy(name, size: 38)
        let h: Float = en ? 14 : 16
        let half = h * LabelAtlas.aspect(spec) / 2
        world.gLabels.append(LabelDraw(spec: spec, center: k.ball + V2(reach + half, 4), height: h,
                                       tint: V4(1, 0.86, 0.66, a)))
    }

    // MARK: Bursts

    private func burst(_ shell: Shell, at p: V2, size: Float, col: Int, col2: Int) {
        guard let s = sky else { return }
        let R = Float(min(s.width, s.height)) * 0.2 * size
        let c1 = Fireworks.palette[col], c2 = Fireworks.palette[col2]
        let k: Float = 2.2
        let v = R * k

        switch shell {
        case .botan:
            sphere(p, n: Int(150 * size + 50), speed: v, k: k, g: 30, life: (1.7, 2.2), col: c1, tail: 0.07, width: 1.4)
        case .kiku:
            sphere(p, n: Int(150 * size + 50), speed: v, k: k, g: 34, life: (1.9, 2.5), col: c1, tail: 0.42)
        case .henka:
            sphere(p, n: Int(140 * size + 40), speed: v, k: k, g: 34, life: (2.1, 2.6), col: c1, col2: c2, change: 0.48, tail: 0.38)
            sphere(p, n: Int(60 * size + 20), speed: v * 0.48, k: k, g: 30, life: (1.6, 2.0), col: Fireworks.palette[(col2 + 4) % 9], tail: 0.1)
        case .yanagi:
            sphere(p, n: Int(90 * size + 30), speed: v * 0.85, k: 1.6, g: 52, life: (3.6, 4.6), col: Fireworks.gold, tail: 2.2, glitter: 0.35, bright: 0.9)
        case .kamuro:
            sphere(p, n: Int(120 * size + 40), speed: v * 0.95, k: 1.45, g: 60, life: (4.2, 5.4), col: V3(1.0, 0.7, 0.34), tail: 2.6, glitter: 0.85, bright: 1.05)
        case .ring:
            ring(p, n: Int(70 * size + 24), speed: v, k: k, life: (1.8, 2.3), col: c1)
            if rng.chance(0.5) { ring(p, n: Int(50 * size + 16), speed: v * 0.6, k: k, life: (1.6, 2.0), col: c2) }
        case .palm:
            let n = Int(rng.r(6, 9))
            let a0 = rng.r(0, 6.28)
            for j in 0..<n {
                let a = a0 + Float(j) / Float(n) * 6.283
                addStar(p: p, v: V2(cos(a), sin(a)) * v * 0.9, life: rng.r(2.2, 2.8), k: 1.7, g: 70, col: Fireworks.gold, b: 1.6,
                        tail: 0.75, glitter: 0.3, width: 1.9)
            }
            sphere(p, n: 40, speed: v * 0.35, k: k, g: 30, life: (1.2, 1.6), col: c1, tail: 0.08)
        case .crossette:
            let n = Int(14 * size + 8)
            for d in sphereDirs(n) {
                let vv = V2(d.x, d.y) * v * 0.8
                let life = rng.r(0.9, 1.1)
                addStar(p: p, v: vv, life: life, k: k, g: 40, col: c1, b: 1.2, tail: 0.3)
                let split = clock + Double(life)
                let at = Fireworks.position(p, vv, k, 40, life)
                events.append(Event(at: split, run: { [unowned self] in
                    let a0 = rng.r(0, 6.28)
                    for q in 0..<4 {
                        let a = a0 + Float(q) * 1.5708
                        self.addStar(p: at, v: V2(cos(a), sin(a)) * v * 0.32, life: rng.r(0.8, 1.1), k: k, g: 40, col: c1, b: 1.1, tail: 0.25)
                    }
                    self.world.sound?.crackle(x: at.x, n: 2)
                }))
            }
        case .senrin:
            sphere(p, n: 30, speed: v * 0.5, k: k, g: 30, life: (0.5, 0.7), col: Fireworks.gold, tail: 0.1, bright: 0.6)
            for d in sphereDirs(Int(9 * size + 5)) {
                let q = p + V2(d.x, d.y) * R * 0.75
                let colk = Fireworks.palette.randomElement()!
                events.append(Event(at: clock + Double(rng.r(0.35, 0.75)), run: { [unowned self] in
                    self.sphere(q, n: 26, speed: v * 0.24, k: k, g: 30, life: (0.9, 1.3), col: colk, tail: 0.05, bright: 1.1)
                    self.lights.append(Light(p: q, col: colk, t0: self.clock, peak: 0.25, radius: R * 0.5))
                    self.world.sound?.crackle(x: q.x, n: 1)
                }))
            }
        case .strobe:
            sphere(p, n: Int(110 * size + 30), speed: v * 0.9, k: 1.9, g: 46, life: (2.6, 3.4), col: Fireworks.palette[7], tail: 0.05, strobe: 7)
        }

        lights.append(Light(p: p, col: c1 * 0.6 + V3(0.4, 0.4, 0.4), t0: clock, peak: 0.9 * size + 0.3, radius: R * 2.2))
        for _ in 0..<Int(3 + size * 3) {
            smoke.append(Smoke(p: p + V2(rng.r(-R, R), rng.r(-R, R)) * 0.45, v: V2(rng.r(-4, 4), rng.r(-6, 2)), r: R * rng.r(0.3, 0.55),
                               t0: clock, life: rng.r(9, 16), a: rng.r(0.05, 0.09)))
        }
        world.sound?.boom(at: p, size: size, crackle: shell == .kamuro || shell == .strobe || shell == .senrin)
        lastBurst = (p, clock)
        if size > 1.12 || shell == .senrin { world.cast.cheer() }
    }

    private func sphereDirs(_ n: Int) -> [V3] {
        let rot = simd_quatf(angle: rng.r(0, 6.28), axis: simd_normalize(SIMD3<Float>(rng.r(-1, 1), rng.r(-1, 1), rng.r(-1, 1)) + SIMD3(0, 0, 0.01)))
        let golden: Float = 2.39996323
        return (0..<n).map { i in
            let y = 1 - (Float(i) + 0.5) / Float(n) * 2
            let r = sqrt(max(1 - y * y, 0))
            let a = Float(i) * golden + rng.r(-0.08, 0.08)
            let d = rot.act(SIMD3(cos(a) * r, y, sin(a) * r))
            return V3(d.x, d.y, d.z)
        }
    }

    private func sphere(_ p: V2, n: Int, speed: Float, k: Float, g: Float, life: (Float, Float), col: V3, col2: V3? = nil,
                        change: Float = 2, tail: Float, glitter: Float = 0, strobe: Float = 0, bright: Float = 1, width: Float = 1) {
        for d in sphereDirs(n) {
            let sp = speed * rng.r(0.95, 1.04)
            // Stars on the near side of the sphere read brighter; the limb crowds, as in a photograph.
            let depth = 0.78 + 0.22 * d.z
            addStar(p: p, v: V2(d.x, d.y) * sp, life: rng.r(life.0, life.1), k: k, g: g, col: col, col2: col2, change: change,
                    b: bright * depth, tail: tail, glitter: glitter, strobe: strobe, width: width)
        }
    }

    private func ring(_ p: V2, n: Int, speed: Float, k: Float, life: (Float, Float), col: V3) {
        let tilt = rng.r(0.15, 1.2), spin = rng.r(0, 6.28)
        for j in 0..<n {
            let a = Float(j) / Float(n) * 6.283
            var d = V2(cos(a), sin(a) * cos(tilt))
            d = V2(d.x * cos(spin) - d.y * sin(spin), d.x * sin(spin) + d.y * cos(spin))
            addStar(p: p, v: d * speed * rng.r(0.98, 1.02), life: rng.r(life.0, life.1), k: k, g: 30, col: col, b: 1.1, tail: 0.18)
        }
    }

    /// `cool` skips the white-hot flash of a star born in a burst (sparks shed from a fountain).
    /// `width` thickens a star (palm comets); `size` enlarges its head (peony stars).
    private func addStar(p: V2, v: V2, life: Float, k: Float, g: Float, col: V3, col2: V3? = nil, change: Float = 2, b: Float,
                         tail: Float, glitter: Float = 0, strobe: Float = 0, width: Float = 1, cool: Bool = false, hand: Bool = false) {
        let c2 = col2 ?? col
        let flags: Float = (cool ? 2 : 0) + (width > 1.5 ? 4 : 0) + (width > 1.15 && width <= 1.5 ? 8 : 0) + (width < 0.9 ? 16 : 0) + (hand ? 32 : 0)
        stars.append(StarGPU(a: V4(p.x, p.y, v.x, v.y), b: V4(Float(clock), life, k, g),
                             c: V4(col.x, col.y, col.z, b), d: V4(c2.x, c2.y, c2.z, change),
                             e: V4(tail, glitter, strobe, rng.f() * 0.99 + flags)))
    }

    static func position(_ p0: V2, _ v0: V2, _ k: Float, _ g: Float, _ t: Float) -> V2 {
        let G = V2(0, g)
        let e = exp(-k * t)
        return p0 + G / k * t + (v0 - G / k) * (1 - e) / k
    }

    /// Smoke from something near at hand (firecrackers): grey, in front of the windows, gone in a few seconds.
    func addSmoke(_ p: V2, r: Float) {
        smoke.append(Smoke(p: p, v: V2(rng.r(-8, 8), rng.r(-22, -8)), r: r, t0: clock, life: rng.r(2.5, 4), a: rng.r(0.16, 0.26), front: true))
    }

    // MARK: Light on the desk

    /// How much burst light reaches a point, and its colour.
    func light(at q: V2) -> V3 {
        var acc = V3(0, 0, 0)
        for h in [handLight, kidLight].compactMap({ $0 }) {
            let d = simd_distance(h.p, q) / h.radius
            acc += h.col * (h.peak / (1 + d * d * 4))
        }
        for l in lights {
            let t = Float(clock - l.t0)
            let flash = exp(-t * 7) + 0.22 * exp(-t * 1.1)
            let d = simd_distance(l.p, q) / l.radius
            acc += l.col * (l.peak * flash / (1 + d * d * 2.5))
        }
        return acc
    }

    /// How far the sky has darkened for the show, 0…1.
    private(set) var dusk: Float = 0
    var veilStrength: Float = 0.5

    func emit(sky back: inout [SpriteGPU], front: inout [SpriteGPU], fade: Float, dt: Float) {
        dusk += ((active || showing ? 1 : 0) - dusk) * min(dt * 0.6, 1)
        if dusk < 0.002 && !active && !showing { dusk = 0 }
        if dusk > 0 {
            for s in world.desk.screens {
                back.append(SpriteGPU(a: V4(Float(s.minX), Float(s.minY), 0, dusk * veilStrength * fade),
                                      b: V4(SK.veil.rawValue, 0.015, 0.02, 0.055), c: V4(Float(s.width), Float(s.height), 0, 0)))
            }
        }
        let now = clock
        for l in lights {
            let t = Float(now - l.t0)
            let flash = exp(-t * 9)
            if flash > 0.02 {
                back.append(sprite(.glow, l.p, r: l.radius * 0.55, a: 0.55 * flash * l.peak * fade, w: 1, c: V4(l.col.x, l.col.y, l.col.z, 1)))
            }
        }
        for s in smoke {
            let t = Float(now - s.t0)
            let k = min(t / 1.2, 1) * (1 - smoothstepf(s.life * 0.55, s.life, t))
            let lit = light(at: s.p)
            let col = V3(0.16, 0.17, 0.21) + lit * 0.9
            let sp = sprite(.smoke, s.p, r: s.r, a: s.a * k * fade, seed: Float(s.t0.truncatingRemainder(dividingBy: 97)), w: 1,
                            c: s.front ? V4(0.62, 0.6, 0.6, 1) : V4(col.x, col.y, col.z, 1))
            if s.front { front.append(sp) } else { back.append(sp) }
        }
        for r in rising {
            let u = Float((now - r.t0) / r.dur)
            let head = Fireworks.riseAt(r, u), tail = Fireworks.riseAt(r, max(u - (r.shaku ? 0.16 : 0.09), 0))
            back.append(beam(tail, head, width: r.shaku ? 1.8 : 1.1, alpha: 0.9 * fade, col: V3(1, 0.78, 0.5)))
            back.append(sprite(.glow, head, r: r.shaku ? 16 : 9, a: 0.5 * fade, w: 1, c: V4(1, 0.75, 0.45, 1)))
        }
        // The hand: a charging ember, or the line it is writing.
        if let h = hand {
            if h.drawing { front.append(contentsOf: trailBeams(h.path, alpha: 0.95 * fade)) } else {
                let c = charge(h)
                let full = c >= 0.98
                let pulse: Float = full ? 0.8 + 0.2 * sin(Float(now) * 12) : 1
                front.append(sprite(.glow, h.start, r: (20 + 60 * c) * pulse, a: (0.3 + 0.4 * c) * fade, w: 1, c: V4(1, 0.46, 0.16, 1)))
                front.append(sprite(.glow, h.start, r: 6 + 9 * c, a: (0.7 + 0.25 * c) * fade, w: 1, c: V4(1, 0.7, 0.36, 1)))
                front.append(sprite(.glow, h.start, r: (2 + 2.6 * c) * (full ? pulse : 1), a: fade, w: 1, c: V4(1, 0.95, 0.82, 1)))
            }
        }
        for t in trails {
            let k = Float(now - t.t0) / 1.4
            if k < 1 { front.append(contentsOf: trailBeams(t.path, alpha: (1 - k) * (1 - k) * 0.85 * fade)) }
        }
        // Burst light catches the top edges of windows and the Dock.
        guard !lights.isEmpty || handLight != nil || kidLight != nil else { return }
        var edges: [(V2, V2)] = world.desk.windows.map {
            (V2(Float($0.rect.minX) + 8, Float($0.rect.minY) + 0.5), V2(Float($0.rect.maxX) - 8, Float($0.rect.minY) + 0.5))
        }
        if let d = world.desk.dock { edges.append((V2(Float(d.minX) + 14, Float(d.minY) + 0.5), V2(Float(d.maxX) - 14, Float(d.minY) + 0.5))) }
        for (a, b) in edges {
            let n = max(Int(simd_distance(a, b) / 40), 1)
            for j in 0..<n {
                let p0 = mix(a, b, t: Float(j) / Float(n)), p1 = mix(a, b, t: Float(j + 1) / Float(n))
                let lit = light(at: (p0 + p1) * 0.5)
                let m = max(lit.x, max(lit.y, lit.z))
                guard m > 0.03 else { continue }
                front.append(beam(p0, p1, width: 1.2, alpha: min(m * 0.6, 0.7) * fade, col: lit / m))
            }
        }
    }

    /// A line written in embers: the newest stretch hot, the rest cooling to red.
    private func trailBeams(_ path: [V2], alpha: Float) -> [SpriteGPU] {
        guard path.count > 1 else { return [] }
        var out: [SpriteGPU] = []
        let n = path.count
        for j in 1..<n {
            let age = Float(n - j) / 90
            let hot = max(0, 1 - age)
            out.append(beam(path[j - 1], path[j], width: 1.5, alpha: alpha * (0.55 + 0.45 * hot), col: V3(1, 0.45 + 0.4 * hot, 0.16 + 0.3 * hot)))
        }
        return out
    }

    private func beam(_ a: V2, _ b: V2, width: Float, alpha: Float, col: V3) -> SpriteGPU {
        SpriteGPU(a: V4(a.x, a.y, width, alpha), b: V4(SK.beam.rawValue, col.x, col.y, col.z), c: V4(b.x, b.y, 0, 0))
    }
}

extension Float { var d: Double { Double(self) } }

@inline(__always) func smoothstepf(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clampf((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}

let fireworksShaderSource = #"""
struct Star { float4 a; float4 b; float4 c; float4 d; float4 e; };
struct FW { float now; float wind; float2 pad; };

struct StarOut {
    float4 pos [[position]];
    float2 local;
    float2 world;
    float hl [[flat]];
    float r [[flat]];
    float tA [[flat]];
    float tB [[flat]];
    float seed [[flat]];
    float grainy [[flat]];
    float hand [[flat]];
    float3 col [[flat]];
    float inten [[flat]];
};

constant int SEG = 8;

float2 starAt(float2 p0, float2 v0, float k, float2 G, float t) {
    float e = exp(-k * t);
    return p0 + G / k * t + (v0 - G / k) * (1.0 - e) / k;
}

vertex StarOut starV(uint vid [[vertex_id]], uint iid [[instance_id]], device const Star* S [[buffer(0)]],
                     constant U& u [[buffer(1)]], constant FW& fw [[buffer(3)]]) {
    Star s = S[iid / SEG];
    int seg = int(iid % SEG);
    StarOut o;
    float age = fw.now - s.b.x;
    float life = s.b.y;
    if (age < 0.0 || age > life) { o.pos = float4(-9, -9, 0, 1); return o; }
    float tail = s.e.x;
    float ta = max(age - tail * float(seg) / float(SEG), 0.0);
    float tb = max(age - tail * float(seg + 1) / float(SEG), 0.0);
    // A tail not yet drawn out would stack its segments on the birth point as one white dot.
    if (seg > 0 && ta <= 0.0) { o.pos = float4(-9, -9, 0, 1); return o; }
    float2 G = float2(fw.wind, s.b.w);
    float2 A = starAt(s.a.xy, s.a.zw, s.b.z, G, ta);
    float2 B = starAt(s.a.xy, s.a.zw, s.b.z, G, tb);
    float f = float(seg) / float(SEG);
    float flags = floor(s.e.w);
    float fl = fmod(flags, 16.0);
    float wide = fmod(fl, 8.0) > 3.5 ? 1.9 : (fl > 7.5 ? 1.45 : (fmod(flags, 32.0) > 15.5 ? 0.55 : 1.0));
    o.hand = flags > 31.5 ? 1.0 : 0.0;
    float r = (0.85 + 0.55 * (1.0 - age / life)) * (1.0 - 0.55 * f) * wide;
    float R = r * 5.0;
    float2 axis = A - B;
    float len = length(axis);
    float2 dir = len > 1e-3 ? axis / len : float2(1, 0);
    float2 nrm = float2(-dir.y, dir.x);
    float hl = len * 0.5;
    float2 q = quadV[vid];
    float2 local = float2(q.x * (hl + R), q.y * R);
    float2 c = (A + B) * 0.5;
    o.world = c + dir * local.x + nrm * local.y;
    o.pos = float4(toNDC(o.world, u), 0, 1);
    o.local = local; o.hl = hl; o.r = r;

    float x = age / life;
    float3 col = mix(s.c.rgb, s.d.rgb, smoothstep(s.d.w - 0.04, s.d.w + 0.04, x));
    // White-hot at the break, the chemistry's colour while burning, ember red as it dies.
    bool cool = fmod(flags, 4.0) > 1.5;
    if (!cool) col = mix(mix(col, float3(1.0, 0.97, 0.9), 0.6), col, smoothstep(0.0, 0.07, age));
    col = mix(col, col * float3(1.0, 0.55, 0.3), smoothstep(0.7, 1.0, x));
    float seed = s.e.w - flags;
    col = mix(col, float3(1.0, 0.5, 0.18), f * 0.7);
    float inten = s.c.a * pow(1.0 - f, 1.3) * (1.0 - smoothstep(0.78, 1.0, x));
    if (s.e.y > 0.0) {
        float g = hash21(float2(seed * 91.0 + float(seg), floor(fw.now * 26.0)));
        inten *= mix(1.0, 0.25 + 1.6 * step(0.62, g), s.e.y * smoothstep(0.1, 0.4, x));
    }
    if (s.e.z > 0.0) inten *= step(0.45, fract(fw.now * s.e.z + seed * 3.0)) * 1.3;
    if (x > 0.82) inten *= 0.6 + 0.8 * step(0.5, hash21(float2(seed * 13.0, floor(fw.now * 18.0))));
    o.col = col; o.inten = inten;
    o.tA = s.b.x + ta; o.tB = s.b.x + tb; o.seed = seed;
    // Tails of charcoal stars break into sparks; the head of a colour star stays smooth.
    o.grainy = seg == 0 ? s.e.y * 0.5 : saturate(0.55 + s.e.y);
    return o;
}

fragment float4 starF(StarOut in [[stage_in]], constant U& u [[buffer(1)]], device const float4* occ [[buffer(2)]]) {
    if (in.hand < 0.5 && occluded(in.world, occ, u.occN)) discard_fragment();
    float2 p = in.local;
    float d = length(float2(max(abs(p.x) - in.hl, 0.0), p.y));
    // Sparks shed along the tail: each grain keyed to when it was shed, so it stays put and twinkles.
    float along = saturate((p.x + in.hl) / max(2.0 * in.hl, 1e-3));
    float shed = in.tA - (1.0 - along) * (in.tA - in.tB);
    float grain = hash21(float2(in.seed * 97.0, floor(shed * 90.0)));
    float tw = hash21(float2(grain * 31.0, floor(u.time * 24.0)));
    float sparkle = mix(1.0, (0.2 + 1.8 * step(0.55, grain)) * (0.6 + 0.8 * tw), in.grainy);
    float core = exp(-(d * d) / (in.r * in.r) * 1.6);
    float halo = exp(-(d * d) / (in.r * in.r * 5.0)) * 0.28;
    float e = in.inten * sparkle;
    float3 hot = in.col * e * (core * 1.7 + halo);
    float3 rgb = 1.0 - exp(-hot * 1.5);
    // Light adds; only the white-hot core covers what is behind it a little.
    float a = saturate(core * e * 0.35);
    return float4(rgb, a);
}
"""#
