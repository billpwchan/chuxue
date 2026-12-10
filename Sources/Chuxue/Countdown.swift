import AppKit
import CoreText
import simd

/// 跨年: at midnight on New Year's Eve a swarm of lights rises from the Dock, counts down from ten
/// in the sky, turns into the new year, then falls away as golden rain while the fireworks go up
/// and the snowmen cheer. Picked by hand on any other day, it rehearses the moment a few seconds in.
final class Countdown {
    struct Drone { var p: V2; var v: V2 = .zero; var target: V2; var on: Float = 0; var want: Float = 0; var tw: Float }

    unowned let world: World
    var active = false
    private(set) var running = false
    var struck: Bool { running && clock >= zeroAt }
    private var clock: Double = 0
    private var zeroAt: Double = 0
    private var endAt: Double = 0
    private var drones: [Drone] = []
    private var shown = ""
    private var box: (c: V2, h: Float)?
    /// No clear sky big enough: the lights are drawn in front of the windows instead.
    private var inFront = false
    private var salvoFired = false, zeroFired = false, rained = false
    private var nextLaunch: Double = 0
    private var rehearseAt: Double = -1
    private var armed = false
    private var lookAt: Double = 0
    private(set) var beat = 0
    private(set) var year = 2027

    static let count = 480
    /// December 31 is the same night whatever calendar the Mac is set to.
    private static var gregorian: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    /// Dots for each shape, in units of the digits' height, centred.
    private var shapes: [String: [V2]] = [:]
    private var spacing: Float = 0

    init(world: World) { self.world = world }

    func reset() {
        running = false; drones.removeAll(); shown = ""; box = nil; rehearseAt = -1; armed = false; beat = 0
    }

    /// Where the snowmen look while the count is on.
    var focus: V2? { running && clock < zeroAt + 6 ? box?.c : nil }
    /// 0…1 while everyone cheers.
    var cheer: Float {
        guard running else { return 0 }
        let z = Float(clock - zeroAt)
        return z < 0 ? 0 : z < 7 ? 1 : max(0, 1 - (z - 7) / 2)
    }

    // MARK: Shapes

    private static func font() -> CTFont {
        let base = NSFont.systemFont(ofSize: 120, weight: .black)
        let f = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 120) } ?? base
        return f as CTFont
    }

    /// The glyphs drawn into a bitmap and filled with dots on a hex grid `s` pixels apart.
    private static func dots(_ text: String, spacing s: Float?, n: Int) -> (pts: [V2], s: Float) {
        let font = font()
        let key = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, key: true]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let W = Int(ceil(b.width)) + 8, H = Int(ceil(b.height)) + 8
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return ([], 1) }
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.textPosition = CGPoint(x: 4 - b.minX, y: 4 - b.minY)
        CTLineDraw(line, ctx)
        guard let raw = ctx.data else { return ([], 1) }
        let px = raw.bindMemory(to: UInt8.self, capacity: W * H)
        func inside(_ x: Float, _ y: Float) -> Bool {
            let ix = Int(x), iy = Int(y)
            return ix >= 0 && iy >= 0 && ix < W && iy < H && px[iy * W + ix] > 140
        }
        func grid(_ s: Float) -> [V2] {
            var pts: [V2] = [], row = 0, y = s * 0.5
            while y < Float(H) {
                var x = s * 0.5 + (row % 2 == 0 ? 0 : s * 0.5)
                while x < Float(W) { if inside(x, y) { pts.append(V2(x, y)) }; x += s }
                y += s * 0.866; row += 1
            }
            return pts
        }
        var sp = s ?? 6
        var pts = grid(sp)
        if s == nil {
            // Find the spacing that fills the shape with about n dots
            var lo: Float = 1, hi: Float = 40
            for _ in 0..<22 {
                sp = (lo + hi) / 2
                pts = grid(sp)
                if pts.count > n { lo = sp } else { hi = sp }
            }
            sp = hi; pts = grid(sp)
        }
        let unit = Float(CTFontGetCapHeight(font))
        let cx = Float(W) / 2, cy = Float(H) / 2
        return (pts.map { V2(($0.x - cx) / unit, ($0.y - cy) / unit) }, sp)
    }

    private func shape(_ text: String) -> [V2] {
        if let s = shapes[text] { return s }
        if spacing == 0 { spacing = Countdown.dots(String(year), spacing: nil, n: Countdown.count).s }
        var pts = Countdown.dots(text, spacing: spacing, n: Countdown.count).pts
        if pts.count > Countdown.count { pts = Array(pts.shuffled(using: &rng).prefix(Countdown.count)) }
        shapes[text] = pts
        return pts
    }

    /// Two strands twisting round each other, where the lights wait before the count.
    private func waitingLine() -> [V2] {
        (0..<Countdown.count).map { i in
            let u = Float(i / 2) / Float(Countdown.count / 2 - 1) - 0.5
            let ph: Float = i % 2 == 0 ? 0 : .pi
            return V2(u * 3.2, sin(u * 10 + ph) * 0.1)
        }
    }

    // MARK: The night itself

    /// New Year's Eve from half past eleven until the first fireworks are over: the display has to stay on for it.
    static func isVigil(_ now: Date = Store.clock()) -> Bool {
        let c = gregorian.dateComponents([.month, .day, .hour, .minute], from: now.addingTimeInterval(30 * 60))
        return c.month == 1 && c.day == 1 && c.hour == 0 && (c.minute ?? 60) < 32
    }

    /// The year that began today, on January 1 only. The minute's grace covers a clock running a hair behind.
    private static func yearBegun(grace: TimeInterval = 0) -> Int? {
        let c = gregorian.dateComponents([.year, .month, .day], from: Store.clock().addingTimeInterval(grace))
        return c.month == 1 && c.day == 1 ? c.year : nil
    }

    // MARK: Placement

    private func place() -> (c: V2, h: Float)? {
        guard let s = world.desk.screens.first else { return nil }
        let wins = world.gOcc.dropFirst(world.desk.dock == nil ? 0 : 1)
        let top = Float(world.desk.menuBarBottom.first ?? 30)
        let bottom = Float(world.stage?.y ?? Float(s.maxY)) - 60
        let half = shape(String(year)).map { $0.x }.max() ?? 1.5
        var best: (Float, V2, Float) = (.infinity, V2(Float(s.midX), Float(s.minY) + Float(s.height) * 0.3), Float(s.height) * 0.17)
        for scale in [Float(0.17), 0.145, 0.12] {
            let h = Float(s.height) * scale
            let yearW = half * 2 * h + 30
            for fx in stride(from: Float(0.15), through: 0.85, by: 0.025) {
                for fy in stride(from: Float(0.1), through: 0.55, by: 0.02) {
                    let c = V2(Float(s.minX) + Float(s.width) * fx, Float(s.minY) + Float(s.height) * fy)
                    if c.y - h * 0.65 < top + 14 || c.y + h * 1.2 > bottom || c.x - yearW / 2 < Float(s.minX) + 16 || c.x + yearW / 2 > Float(s.maxX) - 16 { continue }
                    var hidden: Float = 0
                    for i in 0...8 { for j in 0...3 {
                        let p = c + V2((Float(i) / 8 - 0.5) * yearW, (Float(j) / 3 - 0.5) * h * 1.1)
                        if wins.contains(where: { p.x >= $0.x && p.x <= $0.x + $0.z && p.y >= $0.y && p.y <= $0.y + $0.w }) { hidden += 1 }
                    } }
                    let cost = hidden + abs(fx - 0.5) * 1.5 + abs(fy - 0.28) * 2 + (0.17 - scale) * 30
                    if cost < best.0 { best = (cost, c, h) }
                }
            }
        }
        inFront = best.0 > 6
        return (best.1, best.2)
    }

    /// How much of a shell opening at `p` the windows would hide, 0…9.
    private func covered(_ p: V2) -> Int {
        let wins = world.gOcc.dropFirst(world.desk.dock == nil ? 0 : 1)
        return (0..<9).filter { i in
            let q = p + V2(Float(i % 3 - 1), Float(i / 3 - 1)) * 80
            return wins.contains { q.x >= $0.x && q.x <= $0.x + $0.z && q.y >= $0.y && q.y <= $0.y + $0.w }
        }.count
    }

    // MARK: Running

    func start(lead: Double, year y: Int) {
        guard let dock = world.stage else { return }
        year = y
        shapes.removeAll(); spacing = 0
        box = place()
        running = true
        zeroAt = clock + lead
        endAt = zeroAt + 30
        salvoFired = false; zeroFired = false; rained = false
        shown = ""; beat = 0
        nextLaunch = zeroAt + 0.8
        drones = (0..<Countdown.count).map { _ in
            let x = rng.r(dock.x0 + 30, dock.x1 - 30)
            let p = V2(x, dock.y - 2)
            return Drone(p: p, v: V2(rng.r(-20, 20), -rng.r(60, 160)), target: p, tw: rng.r(0, 6.28))
        }
    }

    /// Hands out the points of a shape to the lights: matched left to right, the rest go dark where they are.
    private func show(_ text: String, pts: [V2]) {
        guard shown != text, let b = box else { return }
        shown = text
        func key(_ q: V2) -> Float { q.x + q.y * 0.2 }
        let targets: [V2] = pts.map { (q: V2) -> V2 in b.c + q * b.h }.sorted { key($0) < key($1) }
        let order: [Int] = drones.indices.sorted { key(drones[$0].p) < key(drones[$1].p) }
        let m = targets.count, n = order.count
        var used = Set<Int>()
        for (k, t) in targets.enumerated() {
            let i = order[min(n - 1, k * n / max(m, 1))]
            used.insert(i)
            drones[i].target = t
            drones[i].want = 1
        }
        for i in drones.indices where !used.contains(i) { drones[i].want = 0; drones[i].target = drones[i].p }
    }

    /// The panel's “count down again”: midnight is rehearsed a moment later.
    func rehearse() {
        guard active, !running else { return }
        rehearseAt = clock + 0.6
    }

    func update(_ dt: Float) {
        clock += Double(dt)
        guard active else { if running || armed { reset() }; return }
        if !armed {
            armed = true
            // Chosen by hand, it rehearses midnight shortly after the snow comes in.
            if (world.settings.sceneMode == SceneID.countdown.rawValue || Store.shared.isTrying(.countdown)) && secondsToMidnight() == nil { rehearseAt = clock + 4 }
        }
        if !running, rehearseAt > 0, clock >= rehearseAt {
            rehearseAt = -1
            let cal = Countdown.gregorian, now = Store.clock()
            let y = cal.component(.year, from: now) + (cal.component(.month, from: now) == 1 && cal.component(.day, from: now) <= 15 ? 0 : 1)
            start(lead: 12.5, year: y)
        }
        // Midnight was missed (the Mac asleep or locked, or behind a full-screen app): it plays once when the desktop is next seen that day
        if !running, rehearseAt < 0, clock >= lookAt {
            lookAt = clock + 1
            if let y = Countdown.yearBegun(), UserDefaults.standard.integer(forKey: "countdownSeen") != y, (world.firstSnowAge ?? 99) > 32 { rehearseAt = clock + 4 }
        }
        // The real thing
        if !running, let left = secondsToMidnight(), left <= 13.5, left > 1 {
            start(lead: left, year: Countdown.gregorian.component(.year, from: Store.clock().addingTimeInterval(left)))
        }
        guard running, let b = box else { return }
        let z = clock - zeroAt
        if z > endAt - zeroAt { running = false; drones.removeAll(); return }

        if z < -10 { show("~", pts: waitingLine()) }
        else if z < 0 {
            let k = Int(ceil(-z))
            if shown != String(k) { beat += 1 }
            show(String(k), pts: shape(String(k)))
        } else if !rained {
            show(String(year), pts: shape(String(year)))
        }
        // Shells timed to open just after the year appears, on either side of it and above
        if !salvoFired && z > -0.8, let s = world.desk.screens.first {
            salvoFired = true
            let fw = world.fireworks
            let w = (shape(String(year)).map { $0.x }.max() ?? 1.5) * b.h
            for (dx, dy, sh, sz) in [(-1.9, -0.5, Shell.kamuro, Float(0.8)), (1.9, -0.5, .kamuro, 0.8), (-1.2, -1.7, .kiku, 0.6), (1.2, -1.7, .henka, 0.6)] as [(Float, Float, Shell, Float)] {
                // Beside the year if that sky is clear, else past its twin on the other side, else under the year
                let side: Float = dx < 0 ? -1 : 1
                let spots = [V2(dx * w, dy * b.h), V2(-dx * 1.6 * w, dy * b.h), V2(side * 0.62 * w, (dy < -1 ? -1.6 : 1.9) * b.h)].map { b.c + $0 }
                    .filter { $0.x > Float(s.minX) + 70 && $0.x < Float(s.maxX) - 70 }
                guard let to = spots.min(by: { covered($0) < covered($1) }) else { continue }
                fw.launch(sh, to: to, size: sz, arriveIn: 1.7 + Double(rng.r(-0.08, 0.08)))
            }
        }
        if !zeroFired && z >= 0 {
            zeroFired = true; beat += 1
            if let y = Countdown.yearBegun(grace: 60) { UserDefaults.standard.set(y, forKey: "countdownSeen") }
        }
        if z > 5 && !rained {
            rained = true
            world.fireworks.goldRain(drones.filter { $0.on > 0.5 }.map { $0.p })
            for i in drones.indices { drones[i].want = 0 }
        }
        if z > 0.8 && z < 22 && clock >= nextLaunch {
            let fw = world.fireworks
            if z > 17 && z < 19 {
                // the finale: a sky full at once
                for _ in 0..<3 { fw.launchRandom(size: rng.r(1.0, 1.3), quick: false, shell: [.kamuro, .kiku, .yanagi].randomElement(using: &rng)!) }
                nextLaunch = clock + 2.2
            } else if z < 5, let s = world.desk.screens.first {
                // While the year is up, shells open beside it, not over it
                let w = (shape(String(year)).map { $0.x }.max() ?? 1.5) * b.h + 90
                let left = b.c.x - w - Float(s.minX), right = Float(s.maxX) - (b.c.x + w)
                let goLeft = left > 60 && (right < 60 || rng.chance(0.5))
                var to = V2(goLeft ? Float(s.minX) + rng.r(0, left) : b.c.x + w + rng.r(0, max(right, 1)), Float(s.minY) + Float(s.height) * rng.r(0.12, 0.4))
                if max(left, right) <= 60 || covered(to) > 4 {
                    let under = V2(clampf(b.c.x + w * rng.r(-0.9, 0.9), Float(s.minX) + 70, Float(s.maxX) - 70), b.c.y + b.h * rng.r(1.7, 2.4))
                    if max(left, right) <= 60 || covered(under) < covered(to) { to = under }
                }
                fw.launch([.kiku, .botan, .henka, .crossette].randomElement(using: &rng)!, to: to, size: rng.r(0.55, 0.8))
                nextLaunch = clock + Double(rng.r(0.6, 1.2))
            } else {
                fw.launchRandom(size: rng.r(0.6, 1.0), quick: rng.chance(0.4))
                if rng.chance(0.15) { fw.fan() }
                nextLaunch = clock + Double(rng.r(0.45, 1.2))
            }
        }
        for i in drones.indices {
            var d = drones[i]
            let k: Float = 70, c: Float = 2 * sqrt(k) * 0.95
            d.v += ((d.target - d.p) * k - d.v * c) * dt
            d.p += d.v * dt
            d.on += (d.want - d.on) * min(dt * (d.want > d.on ? 5 : 8), 1)
            drones[i] = d
        }
    }

    private func secondsToMidnight() -> Double? {
        let now = Store.clock(), cal = Countdown.gregorian
        guard cal.component(.month, from: now) == 12, cal.component(.day, from: now) == 31,
              let next = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime) else { return nil }
        let left = next.timeIntervalSince(now)
        return left < 60 ? left : nil
    }

    // MARK: Emit

    func emit(sky: inout [SpriteGPU], front: inout [SpriteGPU], labels: inout [LabelDraw], fade: Float) {
        guard running, let b = box else { return }
        let z = Float(clock - zeroAt)
        // Every second lands with a flash that settles before the next; midnight lands hardest and stays gold.
        let since = z >= 0 ? z : z > -10 ? z - floor(z) : 1
        let hit: Float = z >= 0 ? 1.5 * exp(-since * 1.1) : 0.9 * exp(-since * 4.5)
        let warm = z >= 0 ? V4(1, 0.76, 0.36, 1) : V4(1, 0.9, 0.74, 1)
        let heart = z >= 0 ? V4(1, 0.95, 0.8, 1) : V4(1, 1, 1, 1)
        let r = b.h / 136 * (z >= 0 ? 1.12 : 1), base: Float = z >= 0 ? 0.66 : 0.5
        for d in drones where d.on > 0.01 {
            let tw = 0.85 + 0.15 * sin(Float(clock) * 3.1 + d.tw)
            let halo = sprite(.glow, d.p, r: (8.5 + 3 * hit) * r, a: min(base + 0.3 * hit, 1) * d.on * tw * fade, w: 1, c: warm)
            let core = sprite(.glow, d.p, r: (3.1 + 0.7 * hit) * r, a: d.on * tw * fade, w: 1, c: heart)
            if inFront { front.append(halo); front.append(core) } else { sky.append(halo); sky.append(core) }
        }
    }
}
