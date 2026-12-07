import AppKit
import simd

// GPU instance layouts. Everything is float4 so Swift and MSL agree on alignment.
struct FlakeGPU { var a: V4; var b: V4; var c: V4 }
struct SpriteGPU { var a: V4; var b: V4; var c: V4 }
struct PileGPU { var p0: V4; var p1: V4; var p2: V4 }
struct FigureGPU { var f0: V4; var f1: V4; var f2: V4; var f3: V4; var f4: V4; var f5: V4; var f6: V4; var f7: V4 = .zero }

enum SK: Float { case ball = 0, powder = 1, shadow = 2, bulb = 3, glow = 4, splat = 5, star = 6, wire = 7, smoke = 8, beam = 9, veil = 10, lantern = 11, skyLantern = 12, cracker = 13, qing = 14, scroll = 15, moon = 16, rabbitLantern = 17, mortar = 18, mooncake = 19, sprig = 20, drop = 21, teru = 22, umbrella = 23, acorn = 24, rake = 25, pumpkin = 26, bat = 27, milkyway = 28, sasa = 29, tanzaku = 30 }

@inline(__always) func sprite(_ k: SK, _ p: V2, r: Float, a: Float, rot: Float = 0, seed: Float = 0,
                              w: Float = 0, c: V4 = V4(1, 1, 1, 0)) -> SpriteGPU {
    SpriteGPU(a: V4(p.x, p.y, r, a), b: V4(k.rawValue, rot, seed, w), c: c)
}

/// A shelf snow can settle on: the Dock, a window's top edge, or the bottom of a screen.
/// Heights live in 1-pt cells; elevation (y down) is y + base[i] - h[i].
final class Surface {
    enum Kind: Float { case window = 0, dock = 1, ground = 2 }
    let kind: Kind
    let id: UInt32
    var rect: CGRect
    var x0: Float = 0
    var y: Float = 0
    var n: Int = 0
    var radius: Float
    var cap: Float
    var rank = 0
    var h: [Float] = []
    var base: [Float] = []
    var vis: [UInt8] = []
    var alpha: Float = 1
    var seed: Float
    var spill: [Float] = [0, 0]
    var alive = true

    init(kind: Kind, id: UInt32, rect: CGRect, radius: Float, cap: Float) {
        self.kind = kind; self.id = id; self.rect = rect; self.radius = radius; self.cap = cap
        self.seed = rng.r(0, 100)
        reset(rect)
    }

    var x1: Float { x0 + Float(n - 1) }

    func reset(_ r: CGRect) {
        rect = r
        x0 = Float(r.minX.rounded())
        y = Float(r.minY)
        n = max(Int(r.width.rounded()), 2)
        h = [Float](repeating: 0, count: n)
        vis = [UInt8](repeating: 1, count: n)
        rebuildBase()
    }

    /// Same width, new place: the pile rides along with the window.
    func carry(to r: CGRect) {
        guard Int(r.width.rounded()) == n else { reset(r); return }
        rect = r
        x0 = Float(r.minX.rounded())
        y = Float(r.minY)
    }

    /// Keeps snow where the old and new extents overlap (Dock growing or shrinking).
    func remap(_ r: CGRect) -> [(x: Float, h: Float)] {
        let oldX0 = x0, oldH = h, oldN = n
        let oldY = y
        reset(r)
        var lost: [(Float, Float)] = []
        for i in 0..<oldN {
            let gx = oldX0 + Float(i)
            let j = Int((gx - x0).rounded())
            if j >= 0 && j < n { h[j] = max(h[j], oldH[i]) } else if oldH[i] > 0.3 { lost.append((gx, oldH[i])) }
        }
        if abs(oldY - y) > 0.5 { _ = 0 }
        return lost
    }

    func rebuildBase() {
        base = [Float](repeating: 0, count: n)
        guard radius > 0 else { return }
        for i in 0..<n {
            let d = Float(min(i, n - 1 - i))
            if d < radius {
                let k = radius - d
                base[i] = radius - sqrt(max(radius * radius - k * k, 0))
            }
        }
    }

    @inline(__always) func cell(_ x: Float) -> Int? {
        let i = Int((x - x0).rounded())
        return (i >= 0 && i < n) ? i : nil
    }

    @inline(__always) func top(_ i: Int) -> Float { y + base[i] - h[i] }

    func heightAt(_ x: Float) -> Float {
        let fx = clampf(x - x0, 0, Float(n - 1))
        let i = Int(fx), f = fx - Float(i)
        let j = min(i + 1, n - 1)
        return mixf(h[i], h[j], f)
    }

    func topAt(_ x: Float) -> Float {
        let fx = clampf(x - x0, 0, Float(n - 1))
        let i = Int(fx), f = fx - Float(i)
        let j = min(i + 1, n - 1)
        return y + mixf(base[i] - h[i], base[j] - h[j], f)
    }

    func deposit(_ x: Float, area: Float, width: Float) {
        let c = x - x0
        let hw = max(width * 0.5, 1)
        let lo = max(Int(c - hw), 0), hi = min(Int(c + hw) + 1, n - 1)
        guard lo <= hi else { return }
        @inline(__always) func bell(_ i: Int) -> Float {
            let u = min(abs(Float(i) - c) / (hw + 1), 1)
            return max(0.5 + 0.5 * cos(u * .pi), 0.04)
        }
        var wsum: Float = 0
        for i in lo...hi { wsum += bell(i) }
        let k = area / max(wsum, 0.001)
        h.withUnsafeMutableBufferPointer { hp in
            for i in lo...hi where vis[i] != 0 {
                let w = bell(i) * k
                let room = max(1 - hp[i] / cap, 0)
                hp[i] += w * pow(room, 0.6)
            }
        }
    }

    /// Removes up to `depth` of snow over a span; returns the area removed.
    @discardableResult
    func dig(_ x: Float, width: Float, depth: Float) -> Float {
        let c = x - x0
        let hw = max(width * 0.5, 1)
        let lo = max(Int(c - hw), 0), hi = min(Int(c + hw), n - 1)
        guard lo <= hi else { return 0 }
        var removed: Float = 0
        for i in lo...hi {
            let w = 1 - abs(Float(i) - c) / (hw + 1)
            let d = min(h[i], depth * w)
            h[i] -= d; removed += d
        }
        return removed
    }

    /// Angle of repose plus light diffusion; snow on the rounded ends slides off.
    func relax(_ dt: Float, flip: Bool) -> (left: Float, right: Float) {
        guard n > 3 else { return (0, 0) }
        let repose: Float = 0.85
        h.withUnsafeMutableBufferPointer { hp in
            base.withUnsafeBufferPointer { bp in
                let last = n - 2
                for k in 0...last {
                    let i = flip ? last - k : k
                    let ei = bp[i] - hp[i], ej = bp[i + 1] - hp[i + 1]
                    let diff = ej - ei
                    if diff > repose {
                        let m = min(hp[i], (diff - repose) * 0.45)
                        hp[i] -= m; hp[i + 1] += m
                    } else if diff < -repose {
                        let m = min(hp[i + 1], (-diff - repose) * 0.45)
                        hp[i + 1] -= m; hp[i] += m
                    }
                }
                let k: Float = min(2.4 * dt, 0.2)
                var prev = hp[0]
                for i in 1..<(n - 1) {
                    let cur = hp[i]
                    let lap = prev + hp[i + 1] - 2 * cur
                    hp[i] = cur + k * lap * 0.5
                    prev = cur
                }
            }
        }
        // Spill from the very ends, where the corner has curved away.
        var left: Float = 0, right: Float = 0
        let hold: Float = radius > 0 ? 0.6 : 2.0
        if h[0] > hold { left = (h[0] - hold) * 0.5; h[0] -= left }
        if h[n - 1] > hold { right = (h[n - 1] - hold) * 0.5; h[n - 1] -= right }
        return (left, right)
    }

    var totalSnow: Float { h.reduce(0, +) }
}

struct Flake {
    var p: V2
    var v: V2
    var fall: Float
    var size: Float
    var alpha: Float
    var layer: UInt8
    var kind: UInt8
    var phase: Float
    var sway: Float
    var swayF: Float
    var rot: Float
    var spin: Float
    var seed: Float
}

struct Clump { var p: V2; var v: V2; var r: Float; var rot: Float; var vr: Float; var seed: Float; var age: Float = 0 }
struct Puff { var p: V2; var v: V2; var r: Float; var life: Float; var maxLife: Float; var a: Float }

final class World {
    let desk = Desk()
    let settings = Settings.shared
    var dockSurf: Surface?
    var winSurf: [UInt32: Surface] = [:]
    var grounds: [Surface] = []
    var surfaces: [Surface] = []
    var flakes: [Flake] = []
    var clumps: [Clump] = []
    var puffs: [Puff] = []
    lazy var cast = Cast(world: self)

    var time: Double = 0
    private var lastTick: Double = 0
    private var startedAt: Double = 0

    /// The very first launch: the app's first snow falls on bare ground, thin at first, then a
    /// proper fall that settles quickly, and the snowmen rise out of it once there is snow to rise from.
    private var firstSnowAt: Double?
    func beginFirstSnow() { firstSnowAt = time }
    var firstSnowAge: Float? {
        guard let t0 = firstSnowAt, scene.fall == .snow else { return nil }
        let a = Float(time - t0)
        return a < 90 ? a : nil
    }
    private var firstSnowFall: Float {
        guard let a = firstSnowAge else { return 1 }
        if a < 10 { return 0.05 + 0.45 * smoothf(a / 10) }
        if a < 45 { return 0.5 + 1.1 * smoothf((a - 10) / 14) }
        return 1 + 0.6 * (1 - smoothf((a - 45) / 40))
    }
    private var firstSnowSettle: Float {
        guard let a = firstSnowAge else { return 1 }
        return 1 + 15 * (1 - smoothf((a - 50) / 35))
    }
    private var lastWinPoll: Double = -1
    private var lastMoveAt: Double = -10
    private var spaceChangedAt: Double = -10
    private var cache: [UInt32: (rect: CGRect, h: [Float], t: Double)] = [:]
    private var flip = false
    var wind: Float = 0
    /// A passing gust on top of the breeze (the sakura scene's 花吹雪).
    var gust: Float = 0
    var cursor = V2(0, 0)
    var cursorV = V2(0, 0)
    var playMode = false
    /// Pointer state from a script instead of the real mouse (offscreen filming).
    var scripted: (cursor: V2, option: Bool, down: Bool)?
    /// The primary button, read every frame from the script or the hardware, so a press that
    /// outlives the overlay taking the mouse still ends.
    private(set) var pointerDown = false
    private var optionSince: Double = -1
    var fade: Float = 0
    var minX: Float = 0, maxX: Float = 1920, minY: Float = 0, maxY: Float = 1080

    // Frame outputs.
    var gFlakes: [FlakeGPU] = []
    var flakeRanges = (far: 0..<0, mid: 0..<0, near: 0..<0)
    var gPiles: [PileGPU] = []
    var gHeights: [Float] = []
    var gOcc: [V4] = []
    var gBack: [SpriteGPU] = []
    var gFigures: [FigureGPU] = []
    var gFront: [SpriteGPU] = []
    var gGlass: [SpriteGPU] = []
    var gSky: [SpriteGPU] = []
    var gLabels: [LabelDraw] = []
    var gStars: [StarGPU] = []

    lazy var fireworks = Fireworks(world: self)
    lazy var newYear = NewYear(world: self)
    lazy var midAutumn = MidAutumn(world: self)
    lazy var sakura = Sakura(world: self)
    lazy var rain = Rain(world: self)
    lazy var autumn = Autumn(world: self)
    lazy var qixi = Qixi(world: self)
    lazy var countdown = Countdown(world: self)
    var sound: Sfx?
    private(set) var scene: SceneID = Settings.shared.targetScene
    private var switching = false
    private var sceneCheckedAt: Double = -10
    private var lastDt: Float = 1.0 / 60

    init() {
        desk.refreshScreens()
        rebuildBounds()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.spaceChangedAt = self?.time ?? 0
        }
    }

    func screensChanged() {
        desk.refreshScreens()
        rebuildBounds()
        grounds = []
        lastWinPoll = -1
    }

    private func rebuildBounds() {
        let s = desk.screens
        guard !s.isEmpty else { return }
        minX = Float(s.map(\.minX).min()!); maxX = Float(s.map(\.maxX).max()!)
        minY = Float(s.map(\.minY).min()!); maxY = Float(s.map(\.maxY).max()!)
    }

    var stage: Surface? { dockSurf ?? grounds.first }

    // MARK: Tick

    func advance(to now: Double) {
        if lastTick == 0 { lastTick = now - 1.0 / 60; startedAt = now }
        let rawDt = now - lastTick
        guard rawDt > 0.004 else { return }
        lastTick = now
        let dt = Float(min(rawDt, 1.0 / 20))
        lastDt = dt
        time += Double(dt)

        if time - sceneCheckedAt > 2 {
            sceneCheckedAt = time
            if settings.targetScene != scene { switching = true }
        }
        let target: Float = settings.snowing && !switching ? 1 : 0
        fade += (target - fade) * min(dt * 2.2, 1)
        if abs(fade - target) < 0.002 { fade = target }
        if switching && fade == 0 { enter(settings.targetScene) }
        fireworks.active = scene == .fireworks && settings.snowing
        countdown.active = scene == .countdown && settings.snowing
        fireworks.showing = countdown.running
        let wantSound = settings.sound && (fireworks.active || fireworks.showing) && scripted == nil
        if wantSound && sound == nil { sound = Sfx() }
        if let sfx = sound, sfx.enabled != wantSound {
            if let s = desk.screens.first { sfx.span = (Float(s.minX), Float(s.width), Float(s.height)) }
            sfx.enabled = wantSound
        }

        readInput(now: now)
        // Track windows every frame while something may be dragging them, at 10 Hz otherwise.
        let busy = (scripted?.down ?? (NSEvent.pressedMouseButtons & 1 != 0)) || time - lastMoveAt < 0.6
        if time - lastWinPoll > (busy ? 0.0 : 0.1) { syncSurfaces(dt: Float(time - max(lastWinPoll, 0))); lastWinPoll = time }

        updateWind()
        updateFlakes(dt)
        flip.toggle()
        for s in surfaces { relaxSurface(s, dt) }
        updateClumps(dt)
        updatePuffs(dt)
        cast.update(dt)
        fireworks.senkoTick(dt, pointer: cursor, held: playMode && scene == .fireworks)
        fireworks.handTick(dt, pointer: cursor, play: playMode && scene == .fireworks, down: pointerDown)
        newYear.active = scene == .lunarNewYear && settings.snowing
        newYear.lanternNight = SceneID.isLanternFestival(Date()) || ProcessInfo.processInfo.environment["CHUXUE_LANTERN"] != nil
        newYear.update(dt, pointer: cursor, held: playMode && scene == .lunarNewYear)
        midAutumn.active = scene == .midAutumn && settings.snowing
        midAutumn.update(dt, pointer: cursor, held: playMode && scene == .midAutumn)
        sakura.active = scene == .sakura && settings.snowing
        sakura.update(dt, pointer: cursor, held: playMode && scene == .sakura)
        rain.active = scene == .rain && settings.snowing
        rain.update(dt, pointer: cursor, held: playMode && scene == .rain)
        autumn.active = scene == .autumn && settings.snowing
        autumn.halloween = SceneID.isHalloween(Date()) || ProcessInfo.processInfo.environment["CHUXUE_HALLOWEEN"] != nil
        autumn.update(dt, pointer: cursor, held: playMode && scene == .autumn)
        qixi.active = scene == .qixi && settings.snowing
        qixi.update(dt, pointer: cursor, held: playMode && scene == .qixi)
        countdown.update(dt)
        fireworks.update(dt)
        buildFrame()
    }

    /// Paper, petals or leaves thrown into the air; they tumble down and heap where they land.
    func scatter(_ p: V2, v: V2, kind: UInt8, size: Float, seed: Float? = nil, near: Bool = false) {
        guard flakes.count < 9000 else { return }
        var f = Flake(p: p, v: v, fall: kind == 8 ? 560 : (kind == 4 ? rng.r(24, 40) : (kind == 5 ? rng.r(30, 52) : rng.r(45, 75))) * (near ? 2.2 : 1), size: size,
                      alpha: kind == 8 ? rng.r(0.45, 0.7) : (near ? rng.r(0.45, 0.65) : 1), layer: near ? 2 : 1, kind: kind,
                      phase: rng.r(0, 6.28), sway: rng.r(8, 18), swayF: rng.r(0.6, 1.3), rot: rng.r(0, 6.28), spin: rng.r(-9, 9), seed: seed ?? rng.f())
        f.v = v
        flakes.append(f)
    }

    func spawnSmoke(_ p: V2, r: Float) { fireworks.addSmoke(p, r: r) }

    /// ⌥-click: in winter a snowball, at a fireworks festival a shell of your own to the pointer.
    /// ⌥-clicks so far, for the desktop hints to notice.
    private(set) var clicks = 0

    /// The scene's sky laid over the desktop, behind every window and the Dock. `warmth` tints the
    /// band low down, where a festival's lanterns would be.
    func skyVeil(_ out: inout [SpriteGPU], alpha: Float, zenith: V3, warmth: Float = 0) {
        guard alpha > 0.002 else { return }
        for s in desk.screens {
            out.append(SpriteGPU(a: V4(Float(s.minX), Float(s.minY), 0, alpha), b: V4(SK.veil.rawValue, zenith.x, zenith.y, zenith.z),
                                 c: V4(Float(s.width), Float(s.height), warmth, 0)))
        }
    }

    func userClick(at p: V2) {
        clicks += 1
        if scene == .fireworks {
            // Fireworks.handTick reads the whole press: a tap is a small shell, a long press a bigger one.
        } else if scene == .countdown && countdown.running {
            fireworks.launch([.kiku, .botan, .henka, .ring, .kamuro].randomElement(using: &rng)!, to: p, size: rng.r(0.7, 1.0))
        } else if scene == .lunarNewYear {
            newYear.firecrackers(at: p)
        } else if scene == .midAutumn {
            midAutumn.dropCake(at: p)
        } else if scene == .sakura {
            sakura.toss(at: p)
        } else if scene == .rain {
            rain.fireflies(at: p)
        } else if scene == .autumn {
            autumn.dropAcorns(at: p)
        } else if scene == .qixi {
            qixi.hangWish()
        } else {
            cast.userThrow(at: p)
        }
    }

    /// Changes scene while everything is faded out: what lay on the desk melts away with it.
    func enter(_ next: SceneID) {
        scene = next
        switching = false
        sceneCheckedAt = time
        flakes.removeAll(); clumps.removeAll(); puffs.removeAll()
        for s in surfaces { for i in s.h.indices { s.h[i] = 0 } }
        fireworks.reset()
        newYear.reset()
        midAutumn.reset()
        sakura.reset()
        rain.reset()
        autumn.reset()
        qixi.reset()
        countdown.reset()
        cast.reset()
    }

    private func readInput(now: Double) {
        let m = NSEvent.mouseLocation
        let p = scripted?.cursor ?? V2(Float(m.x), Float(GlobalGeometry.primaryHeight - m.y))
        let v = (p - cursor) / max(Float(1.0 / 60), 0.001)
        cursorV += (v - cursorV) * 0.35
        cursor = p
        pointerDown = scripted?.down ?? (NSEvent.pressedMouseButtons & 1 != 0)
        let flags = scripted.map { $0.option ? NSEvent.ModifierFlags.option : [] }
            ?? NSEvent.modifierFlags.intersection([.option, .command, .control, .shift])
        if flags == .option {
            if optionSince < 0 { optionSince = now }
        } else { optionSince = -1 }
        let canPlay = scene.hasSnowmen ? settings.snowmen : [.fireworks, .lunarNewYear, .midAutumn, .sakura, .rain, .autumn, .qixi].contains(scene)
        playMode = optionSince >= 0 && now - optionSince > 0.12 && canPlay && fade > 0.5
    }

    private func updateWind() {
        let t = Float(time)
        let base = Float(settings.wind) * 60
        let gust = noise1(t * 0.09) * 12 + noise1(t * 0.31 + 7) * 5
        wind = base + gust * (0.45 + abs(Float(settings.wind))) + self.gust
    }

    // MARK: Surfaces

    private func screenIndex(_ p: CGPoint) -> Int? { desk.screens.firstIndex { $0.contains(p) } }

    private func syncSurfaces(dt: Float) {
        desk.pollWindows()
        if desk.pollDock(now: time) || (dockSurf == nil) != (desk.dock == nil) { syncDock() }
        if grounds.count != desk.screens.count {
            grounds = desk.screens.enumerated().map { (i, r) in
                let g = Surface(kind: .ground, id: UInt32(i), rect: CGRect(x: r.minX, y: r.maxY, width: r.width, height: 0), radius: 0, cap: 7)
                prefill(g, mean: 2.5)
                return g
            }
        }

        let early = time - (startedAt > 0 ? 0 : 0) < 2.5
        let wins = desk.windows
        var seen = Set<UInt32>()
        var moved = 0
        for w in wins {
            if let s = winSurf[w.id], s.rect.origin != w.rect.origin || abs(s.rect.width - w.rect.width) > 1 { moved += 1 }
        }
        let massMove = moved >= 3
        let base = desk.dock != nil ? 1 : 0
        for (k, w) in wins.enumerated() {
            seen.insert(w.id)
            let allowed = settings.windowSnow && hasSky(w.rect)
            if let s = winSurf[w.id] {
                let dx = Float(w.rect.minX - s.rect.minX), dy = Float(w.rect.minY - s.rect.minY)
                let movedNow = abs(dx) > 1.5 || abs(dy) > 1.5
                let resized = abs(w.rect.width - s.rect.width) > 1.5
                if !allowed {
                    shed(s, velocity: .zero)
                    s.alive = false
                    winSurf[w.id] = nil
                    continue
                }
                if movedNow || resized {
                    if massMove {
                        cache[w.id] = (s.rect, s.h, time)
                        s.reset(w.rect)
                    } else if movedNow {
                        let vel = V2(dx, dy) / max(dt, 0.05)
                        let jolt = abs(vel.x) + max(vel.y, 0) * 1.6 + max(-vel.y - 600, 0) * 0.5
                        lastMoveAt = time
                        let frac10 = clampf((jolt - 160) / 900, 0, 0.92)
                        let frac = 1 - pow(1 - frac10, min(dt / 0.1, 1))
                        if frac > 0.01 { shed(s, velocity: vel, fraction: frac, carry: 0.18, knock: frac10) }
                        if resized { s.reset(w.rect) } else {
                            s.carry(to: w.rect)
                            cast.surfaceCarried(s, dx: dx, dy: dy, jolt: jolt)
                        }
                    } else {
                        let lost = s.remap(w.rect)
                        for l in lost { spawnClump(V2(l.x, s.y - l.h * 0.5), v: V2(rng.r(-10, 10), rng.r(-20, 0)), r: clampf(sqrt(l.h * 2), 1, 3)) }
                    }
                    s.alive = true
                }
                if let c = cache[w.id], c.rect == w.rect, s.totalSnow < 1, c.h.count == s.n {
                    s.h = c.h; cache[w.id] = nil
                }
                s.rank = base + k
            } else if allowed {
                let s = Surface(kind: .window, id: w.id, rect: w.rect, radius: 13, cap: 13)
                s.cap = min(13, max(Float(w.rect.minY) - menuBottom(for: w.rect) - 2, 3))
                if let c = cache[w.id], c.rect == w.rect, c.h.count == s.n { s.h = c.h; cache[w.id] = nil }
                else if early { prefill(s, mean: 6.0) }
                s.rank = base + k
                winSurf[w.id] = s
            }
        }
        for (id, s) in winSurf where !seen.contains(id) {
            if time - spaceChangedAt < 2.0 { cache[id] = (s.rect, s.h, time) } else { shed(s, velocity: V2(0, 40)) }
            s.alive = false
            winSurf[id] = nil
        }
        cache = cache.filter { time - $0.value.t < 30 }

        gOcc = []
        if let d = desk.dock { gOcc.append(V4(Float(d.minX), Float(d.minY), Float(d.width), Float(d.height))) }
        for w in wins { gOcc.append(V4(Float(w.rect.minX), Float(w.rect.minY), Float(w.rect.width), Float(w.rect.height))) }

        var list: [Surface] = []
        if let d = dockSurf { d.rank = 0; list.append(d) }
        list += winSurf.values.sorted { $0.rank < $1.rank }
        for g in grounds { g.rank = gOcc.count; list.append(g) }
        surfaces = list
        for s in winSurf.values { computeVisibility(s) }
    }

    private func syncDock() {
        guard let d = desk.dock else {
            if let s = dockSurf { shed(s, velocity: .zero); s.alive = false }
            dockSurf = nil
            return
        }
        let r = CGRect(x: d.minX, y: d.minY, width: d.width, height: 0)
        if let s = dockSurf {
            if s.rect.minY != r.minY && abs(s.rect.minY - r.minY) > 30 {
                shed(s, velocity: .zero); s.reset(r)
            } else {
                let lost = s.remap(r)
                for l in lost { spawnClump(V2(l.x, s.y - l.h * 0.5), v: V2(rng.r(-10, 10), rng.r(-20, 0)), r: clampf(sqrt(l.h * 2), 1, 3)) }
            }
        } else {
            let s = Surface(kind: .dock, id: 0, rect: r, radius: 15, cap: 15)
            prefill(s, mean: 7.5)
            dockSurf = s
        }
    }

    private func prefill(_ s: Surface, mean m0: Float) {
        guard scene.fall.piles, firstSnowAge == nil else { return }
        let mean = scene.fall == .snow ? m0 : m0 * 0.55
        let seed = rng.r(0, 50)
        for i in 0..<s.n {
            let x = Float(i)
            let v = mean * (1 + 0.28 * noise1(x * 0.021 + seed) + 0.12 * noise1(x * 0.09 + seed * 2))
            s.h[i] = max(v - s.base[i] * 0.9, 0)
        }
    }

    private func menuBottom(for r: CGRect) -> Float {
        let p = CGPoint(x: r.midX, y: r.minY + 1)
        if let i = screenIndex(p), i < desk.menuBarBottom.count { return Float(desk.menuBarBottom[i]) }
        return Float(desk.menuBarBottom.first ?? 30)
    }

    private func hasSky(_ r: CGRect) -> Bool {
        let p = CGPoint(x: r.midX, y: r.minY + 1)
        guard let i = screenIndex(p), i < desk.menuBarBottom.count else { return false }
        return Float(r.minY) > Float(desk.menuBarBottom[i]) + 6
    }

    private func computeVisibility(_ s: Surface) {
        let yLine = CGFloat(s.y - 0.5)
        for i in 0..<s.n { s.vis[i] = 0 }
        for sc in desk.screens where sc.minY <= yLine && sc.maxY > yLine {
            let lo = max(Int(Float(sc.minX) - s.x0), 0), hi = min(Int(Float(sc.maxX) - s.x0), s.n)
            if lo < hi { for i in lo..<hi { s.vis[i] = 1 } }
        }
        let count = min(s.rank, gOcc.count)
        for j in 0..<count {
            let o = gOcc[j]
            guard CGFloat(o.y) <= yLine && CGFloat(o.y + o.w) >= yLine else { continue }
            let lo = max(Int(o.x - s.x0) - 1, 0), hi = min(Int(o.x + o.z - s.x0) + 1, s.n)
            if lo < hi { for i in lo..<hi { s.vis[i] = 0 } }
        }
    }

    /// `knock` is how hard the jolt was, for whoever stands on the surface; it defaults to the
    /// fraction shed, but a fast drag polled every frame sheds a little per frame and still knocks hard.
    func shed(_ s: Surface, velocity: V2, fraction: Float = 1, carry: Float = 0.35, knock: Float? = nil) {
        var i = 0
        let v = V2(clampf(velocity.x, -900, 900), clampf(velocity.y, -900, 900)) * carry
        while i < s.n {
            let w = Int(rng.r(3, 13))
            let hi = min(i + w, s.n)
            var vol: Float = 0
            var maxH: Float = 0
            for j in i..<hi where s.vis[j] != 0 { let t = s.h[j] * fraction; vol += t; maxH = max(maxH, t) }
            for j in i..<hi { s.h[j] -= s.h[j] * fraction }
            if vol > 0.6 {
                let pieces = vol > 14 ? 3 : (vol > 5 ? 2 : 1)
                var left = vol
                for k in 0..<pieces {
                    let share = k == pieces - 1 ? left : left * rng.r(0.25, 0.6)
                    left -= share
                    let x = s.x0 + Float(i) + rng.r(0, Float(hi - i))
                    let cx = min(max(Int(x - s.x0), 0), s.n - 1)
                    let p = V2(x, s.top(cx) - maxH * rng.r(0.1, 0.8))
                    let r = clampf(sqrt(share / .pi) * 1.1, 0.8, 6.0)
                    spawnClump(p, v: v + V2(rng.r(-26, 26), rng.r(-55, 10)), r: r)
                }
                if rng.chance(0.55) { spawnPuff(V2(s.x0 + Float(i + hi) * 0.5, s.y - maxH), v: v * 0.4 + V2(rng.r(-24, 24), rng.r(-34, 0)), r: 2 + maxH * 0.9, life: rng.r(0.7, 1.2)) }
            }
            i = hi
        }
        cast.surfaceShed(s, velocity: V2(clampf(velocity.x, -900, 900), clampf(velocity.y, -900, 900)), fraction: knock ?? fraction)
    }

    func shakeAll() {
        for s in winSurf.values { shed(s, velocity: V2(0, -120)) }
        if let d = dockSurf { shed(d, velocity: V2(0, -160)) }
        for g in grounds { for i in 0..<g.n { g.h[i] *= 0.3 } }
        cast.startle()
    }

    private func relaxSurface(_ s: Surface, _ dt: Float) {
        let spill = s.relax(dt, flip: flip)
        if s.kind == .ground { return }
        s.spill[0] += spill.left; s.spill[1] += spill.right
        for e in 0..<2 where s.spill[e] > 5 {
            let x = e == 0 ? s.x0 + 0.5 : s.x1 - 0.5
            let edgeY = s.y + (e == 0 ? s.base[0] : s.base[s.n - 1])
            spawnClump(V2(x, edgeY - 1.5), v: V2((e == 0 ? -1 : 1) * rng.r(6, 20), rng.r(-10, 5)), r: clampf(sqrt(s.spill[e] / .pi) * 1.2, 1, 3.5))
            s.spill[e] = 0
        }
        if !settings.snowing {
            let melt = (1 - fade) * dt * 6
            for i in 0..<s.n { s.h[i] = max(s.h[i] - melt, 0) }
        }
    }

    // MARK: Particles

    func spawnClump(_ p: V2, v: V2, r: Float) {
        // Heaps of paper, petals or leaves come apart as loose pieces, not clumps of snow.
        let mat = scene.pileMaterial
        if mat > 0 {
            let kind: UInt8 = mat == 1 ? 3 : (mat == 2 ? 4 : 5)
            for _ in 0..<max(1, Int(r * 1.3)) {
                scatter(p + V2(rng.r(-r, r), rng.r(-r, r)), v: v + V2(rng.r(-20, 20), rng.r(-30, 10)), kind: kind,
                        size: kind == 5 ? rng.r(7, 11) : rng.r(4.5, 7))
            }
            return
        }
        if clumps.count > 1100 { spawnPuff(p, v: v * 0.3, r: r * 1.5, life: 0.6); return }
        clumps.append(Clump(p: p, v: v, r: r, rot: rng.r(0, 6.28), vr: rng.r(-6, 6), seed: rng.r(0, 100)))
    }

    func spawnPuff(_ p: V2, v: V2, r: Float, life: Float, a: Float = 0.7) {
        if puffs.count > 1600 { return }
        puffs.append(Puff(p: p, v: v, r: r, life: life, maxLife: life, a: a))
    }

    func burst(_ p: V2, n: Int, speed: Float, r: Float, up: Float = 0.6) {
        guard scene.fall == .snow else { return }
        for _ in 0..<n {
            let a = rng.r(0, 2 * .pi)
            let s = rng.r(0.3, 1) * speed
            spawnPuff(p + V2(rng.r(-2, 2), rng.r(-2, 2)), v: V2(cos(a) * s, sin(a) * s * up - speed * 0.25), r: rng.r(r * 0.5, r), life: rng.r(0.45, 0.95), a: rng.r(0.5, 0.9))
        }
    }

    /// First surface whose snow top lies between y0 and y1 at x.
    func landing(x: Float, y0: Float, y1: Float, includeGround: Bool = true) -> (Surface, Float)? {
        var best: (Surface, Float)?
        for s in surfaces {
            if !includeGround && s.kind == .ground { continue }
            guard let i = s.cell(x), s.vis[i] != 0 else { continue }
            let t = s.top(i)
            if y0 <= t + 0.5 && y1 >= t {
                if best == nil || t < best!.1 { best = (s, t) }
            }
        }
        return best
    }

    private func updateClumps(_ dt: Float) {
        var i = 0
        while i < clumps.count {
            var c = clumps[i]
            c.age += dt
            let y0 = c.p.y
            c.v.y += 820 * dt
            c.v.x += (wind * 0.3 - c.v.x) * 0.5 * dt
            c.p += c.v * dt
            c.rot += c.vr * dt
            var dead = c.p.y > maxY + 40 || c.p.x < minX - 200 || c.p.x > maxX + 200
            if !dead, c.age > 0.04, let (s, t) = landing(x: c.p.x, y0: y0, y1: c.p.y + c.r * 0.3) {
                s.deposit(c.p.x, area: .pi * c.r * c.r * 0.9, width: c.r * 2.4)
                if c.r > 1.6 || rng.chance(0.4) {
                    burst(V2(c.p.x, t), n: c.r > 3 ? 3 : 1, speed: 26 + c.r * 6, r: c.r * 1.1, up: 0.8)
                }
                dead = true
            }
            if dead { clumps.swapAt(i, clumps.count - 1); clumps.removeLast() } else { clumps[i] = c; i += 1 }
        }
    }

    private func updatePuffs(_ dt: Float) {
        var i = 0
        while i < puffs.count {
            puffs[i].life -= dt
            if puffs[i].life <= 0 { puffs.swapAt(i, puffs.count - 1); puffs.removeLast(); continue }
            puffs[i].v *= (1 - min(2.6 * dt, 0.5))
            puffs[i].v.y += 22 * dt
            puffs[i].v.x += wind * 0.4 * dt
            puffs[i].p += puffs[i].v * dt
            puffs[i].r += dt * 3
            i += 1
        }
    }

    // MARK: Flakes

    private func newFlake(layer: UInt8, anywhere: Bool) -> Flake {
        let spanL = minX - 90 - max(wind, 0) * 2.5, spanR = maxX + 90 - min(wind, 0) * 2.5
        let x = rng.r(spanL, spanR)
        let y = anywhere ? rng.r(minY - 30, maxY) : minY - rng.r(4, 70)
        var f = Flake(p: V2(x, y), v: .zero, fall: 0, size: 0, alpha: 0, layer: layer, kind: 0,
                      phase: rng.r(0, 6.28), sway: 0, swayF: 0, rot: rng.r(0, 6.28), spin: rng.r(-1.2, 1.2), seed: rng.f())
        if scene.fall == .rain {
            f.kind = 7; f.spin = 0; f.sway = 0; f.swayF = 0
            switch layer {
            case 0: f.size = rng.r(9, 15); f.fall = rng.r(420, 560); f.alpha = rng.r(0.2, 0.34)
            case 1: f.size = rng.r(16, 26); f.fall = rng.r(640, 880); f.alpha = rng.r(0.4, 0.62)
            default: f.size = rng.r(46, 70); f.fall = rng.r(1100, 1400); f.alpha = rng.r(0.08, 0.15)
            }
            // In a passing shower the drops come heavier, not only more of them.
            let heavy = rain.shower
            f.size *= 1 + 0.3 * heavy; f.alpha = min(f.alpha * (1 + 0.5 * heavy), 0.85)
            f.v = V2(wind * 1.4, f.fall)
            return f
        }
        if scene.fall != .snow {
            // Petals and leaves tumble (spin drives the flip), drift wider, fall slower.
            let kind: UInt8 = scene.fall == .petals ? 4 : 5
            f.kind = kind
            f.spin = rng.r(1.2, 3.2) * rng.sign()
            switch (scene.fall, layer) {
            case (.petals, 0): f.size = rng.r(2.2, 3.4); f.fall = rng.r(16, 26); f.alpha = rng.r(0.45, 0.7); f.sway = rng.r(6, 14)
            case (.petals, 1): f.size = rng.r(6, 9.5); f.fall = rng.r(26, 44); f.alpha = rng.r(0.9, 1); f.sway = rng.r(14, 30)
            case (.petals, _): f.size = rng.r(13, 20); f.fall = rng.r(60, 90); f.alpha = rng.r(0.45, 0.65); f.sway = rng.r(20, 40)
            case (.leaves, 0): f.size = rng.r(5, 7.5); f.fall = rng.r(20, 32); f.alpha = rng.r(0.5, 0.75); f.sway = rng.r(6, 14)
            case (.leaves, 1): f.size = rng.r(13, 19); f.fall = rng.r(34, 58); f.alpha = 1; f.sway = rng.r(16, 34)
            default: f.size = rng.r(26, 36); f.fall = rng.r(70, 110); f.alpha = rng.r(0.5, 0.7); f.sway = rng.r(24, 44)
            }
            f.swayF = rng.r(0.3, 0.7)
            f.v = V2(wind * 0.6, f.fall)
            return f
        }
        switch layer {
        case 0:
            f.size = rng.r(0.9, 2.1); f.fall = rng.r(20, 38); f.alpha = rng.r(0.32, 0.7); f.sway = rng.r(3, 9); f.swayF = rng.r(0.4, 0.9)
        case 1:
            if rng.chance(0.15) {
                f.kind = 1; f.size = rng.r(6.5, 11.5); f.fall = rng.r(30, 46); f.alpha = rng.r(0.85, 1); f.sway = rng.r(8, 16); f.swayF = rng.r(0.3, 0.7)
            } else {
                f.size = rng.r(2.3, 5.0); f.fall = rng.r(40, 76); f.alpha = rng.r(0.78, 1); f.sway = rng.r(6, 15); f.swayF = rng.r(0.5, 1.1)
            }
        default:
            f.kind = 2; f.size = rng.r(12, 26); f.fall = rng.r(85, 150); f.alpha = rng.r(0.2, 0.4); f.sway = rng.r(10, 26); f.swayF = rng.r(0.3, 0.7)
        }
        f.v = V2(wind * 0.6, f.fall)
        return f
    }

    private var targets: (Int, Int, Int) {
        let a = Float(settings.amount)
        let area = desk.screens.reduce(Float(0)) { $0 + Float($1.width * $1.height) } / (1920 * 1080)
        let on: Float = settings.snowing ? firstSnowFall * (scene.fall == .rain ? 1 + 2.4 * rain.shower : 1) : 0
        let d = scene.fall.density
        return (Int((260 + 1500 * a) * area * on * d.0), Int((80 + 640 * a) * area * on * d.1), Int((3 + 26 * a) * area * on * d.2))
    }

    private func updateFlakes(_ dt: Float) {
        let (tf, tm, tn) = targets
        var counts = [0, 0, 0]
        for f in flakes { counts[Int(f.layer)] += 1 }
        let fresh = flakes.isEmpty
        let tgt = [tf, tm, tn]
        for l in 0..<3 where counts[l] < tgt[l] {
            let add = fresh ? tgt[l] - counts[l] : min(tgt[l] - counts[l], max(tgt[l] / 90, 2))
            for _ in 0..<add { flakes.append(newFlake(layer: UInt8(l), anywhere: fresh)) }
            counts[l] += add
        }

        let t = Float(time)
        let cur = cursor, cv = cursorV
        let cvLen = simd_length(cv)
        let K: Float = 0.27
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let depth: Float = (f.layer == 0 ? 0.55 : (f.layer == 1 ? 1 : 1.35)) * (f.kind == 7 ? 1.4 : 1)
            let sway = f.sway * cos(f.phase + t * f.swayF * 2.2)
            let tx = wind * depth + sway
            f.v.x += (tx - f.v.x) * min(dt * 1.8, 1)
            f.v.y += (f.fall - f.v.y) * min(dt * 1.8, 1)
            if f.layer > 0 && cvLen > 20 {
                let d = f.p - cur
                let dist = simd_length(d)
                if dist < 120 {
                    let w = (1 - dist / 120) * (1 - dist / 120)
                    let away: V2 = simd_normalize(d + V2(0.01, 0)) * (cvLen * 0.35)
                    let gain: Float = w * min(dt * 7, 1) * (f.layer == 2 ? 0.6 : 1)
                    f.v += (cv * 0.85 + away) * gain
                }
            }
            f.v = V2(clampf(f.v.x, -700, 700), clampf(f.v.y, -500, 700))
            let y0 = f.p.y
            f.p += f.v * dt
            f.rot += f.spin * dt
            var dead = f.p.y > maxY + 30 || f.p.x < minX - 160 || f.p.x > maxX + 160
            // An umbrella in hand keeps the rain off what is under it.
            if !dead && f.kind >= 7 && f.layer >= 1, let c = rain.canopy, abs(f.p.x - c.x) < c.r {
                let k = (f.p.x - c.x) / c.r
                let top = c.y - c.h * (1 - k * k)
                if y0 <= top + 2 && f.p.y >= top {
                    dead = true
                    if f.kind == 7 && rng.chance(0.3) { rain.splash(V2(f.p.x, top), n: 1) }
                }
            }
            if !dead && f.layer == 1 && f.kind >= 7, let (_, t) = landing(x: f.p.x, y0: y0, y1: f.p.y) {
                if f.kind == 7 { rain.splash(V2(f.p.x, t), n: rng.chance(0.5) ? 2 : 1) }
                dead = true
            }
            if !dead && f.layer == 1 && f.kind < 7, let (s, _) = landing(x: f.p.x, y0: y0, y1: f.p.y) {
                let sz = f.kind == 1 ? f.size * 0.42 : f.size
                let k: Float
                switch f.kind {
                case 0, 1, 2: k = scene.fall == .snow ? K : 0
                case 3: k = K
                case 4: k = 0.12
                case 5: k = 0.08
                default: k = 0
                }
                if k > 0 { s.deposit(f.p.x, area: sz * sz * k * firstSnowSettle, width: max(sz * 1.3, 2)) }
                dead = true
            }
            if dead {
                if counts[Int(f.layer)] > tgt[Int(f.layer)] {
                    counts[Int(f.layer)] -= 1
                    flakes.swapAt(i, flakes.count - 1); flakes.removeLast(); continue
                }
                f = newFlake(layer: f.layer, anywhere: false)
            }
            flakes[i] = f
            i += 1
        }
    }

    // MARK: Frame

    private func buildFrame() {
        gFlakes.removeAll(keepingCapacity: true)
        for pass in 0..<3 {
            let start = gFlakes.count
            for f in flakes where f.layer == pass {
                gFlakes.append(FlakeGPU(a: V4(f.p.x, f.p.y, f.size, f.alpha * fade),
                                        b: V4(f.rot, Float(f.kind), f.seed, Float(f.layer)),
                                        c: V4(f.v.x, f.v.y, pass == 0 ? 1 : 0, 0)))
            }
            let r = start..<gFlakes.count
            if pass == 0 { flakeRanges.far = r } else if pass == 1 { flakeRanges.mid = r } else { flakeRanges.near = r }
        }

        gPiles.removeAll(keepingCapacity: true)
        gHeights.removeAll(keepingCapacity: true)
        for s in surfaces where s.n > 2 {
            let off = Float(gHeights.count)
            gHeights.append(contentsOf: s.h)
            gPiles.append(PileGPU(p0: V4(s.x0, s.y, Float(s.n), off),
                                  p1: V4(s.radius, s.cap, Float(s.rank), s.kind.rawValue),
                                  p2: V4(s.alpha * min(fade * 1.5, 1), 0, s.seed, scene.pileMaterial)))
        }

        gBack.removeAll(keepingCapacity: true)
        gFront.removeAll(keepingCapacity: true)
        gGlass.removeAll(keepingCapacity: true)
        gFigures.removeAll(keepingCapacity: true)

        gSky.removeAll(keepingCapacity: true)
        gLabels.removeAll(keepingCapacity: true)
        fireworks.emit(sky: &gSky, front: &gFront, fade: fade, dt: lastDt)
        gStars = fireworks.stars
        fireworks.emitHand(&gGlass, pointer: cursor, fade: fade)
        newYear.emit(sky: &gSky, front: &gFront, glass: &gGlass, pointer: cursor, fade: fade)
        midAutumn.emit(sky: &gSky, front: &gFront, glass: &gGlass, fade: fade)
        sakura.emit(glass: &gGlass, fade: fade)
        rain.emit(sky: &gSky, front: &gFront, glass: &gGlass, fade: fade)
        autumn.emit(sky: &gSky, front: &gFront, glass: &gGlass, fade: fade)
        qixi.emit(sky: &gSky, front: &gFront, figures: &gFigures, labels: &gLabels, fade: fade)
        countdown.emit(sky: &gSky, front: &gFront, labels: &gLabels, fade: fade)
        if settings.lights && scene.hasLights, let d = dockSurf { emitLights(d) }
        cast.emit(back: &gBack, figures: &gFigures, front: &gFront, glass: &gGlass)

        for c in clumps {
            gFront.append(sprite(.ball, c.p, r: c.r, a: fade, rot: c.rot, seed: c.seed, w: 0.35))
        }
        for p in puffs {
            let k = p.life / p.maxLife
            gFront.append(sprite(.powder, p.p, r: p.r, a: p.a * k * sqrt(k) * fade))
        }
    }

    static let bulbColors: [V4] = [
        V4(1.0, 0.24, 0.16, 1), V4(1.0, 0.72, 0.28, 1), V4(0.22, 0.86, 0.45, 1),
        V4(0.32, 0.55, 1.0, 1), V4(1.0, 0.86, 0.62, 1),
    ]

    private func emitLights(_ s: Surface) {
        let spacing: Float = 34
        let start = s.x0 + 26, end = s.x1 - 26
        guard end > start else { return }
        let count = Int((end - start) / spacing)
        let step = (end - start) / Float(max(count, 1))
        let t = Float(time)
        // The string lies on the snow between sockets, so the bulbs read as one strand.
        var prev: V2?
        var wx = start - step * 0.5
        while wx <= end + step * 0.5 {
            let q = V2(wx, s.topAt(wx) + 0.9 + 0.35 * sin(wx * 0.21 + s.seed))
            if let a = prev { gBack.append(SpriteGPU(a: V4(a.x, a.y, 0.42, 0.9 * fade), b: V4(SK.wire.rawValue, 0, 0, 0), c: V4(q.x, q.y, 0, 0))) }
            prev = q
            wx += 5
        }
        for k in 0...count {
            let x = start + Float(k) * step
            let topY = s.topAt(x)
            let p = V2(x, topY + 0.6)
            let col = World.bulbColors[k % World.bulbColors.count]
            let h = hashf(Float(k) * 1.37)
            let breathe = 0.8 + 0.2 * sin(t * (0.7 + h * 0.6) + h * 20)
            let flick: Float = hashf(Float(k) + floor(t * 3)) > 0.988 ? 0.45 : 1
            let inten = breathe * flick * fade
            let tilt = (h - 0.5) * 0.8 + sin(t * 1.1 + h * 9) * 0.03
            let tip = p + V2(sin(tilt) * 2.8, -2.8 * cos(tilt))
            gBack.append(sprite(.glow, p + V2(0, 0.5), r: 30, a: 0.42 * inten, w: 0.32, c: col))
            gBack.append(sprite(.bulb, tip, r: 2.55, a: fade, rot: tilt, seed: inten, c: col))
            gBack.append(sprite(.glow, tip + V2(sin(tilt) * 1.4, -1.4), r: 15, a: 0.62 * inten, w: 1, c: col))
        }
    }
}
