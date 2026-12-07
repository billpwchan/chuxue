import AppKit
import simd

enum Target {
    case snowman(Snowman)
    case glass
}

final class Ball {
    var p: V2
    var r: Float
    var rot: Float = 0
    weak var surf: Surface?
    var carried = false
    var age: Float = 0
    let seed = Float(rng.i(256))
    init(p: V2, r: Float, surf: Surface?) { self.p = p; self.r = r; self.surf = surf }
}

final class Hat {
    var p: V2
    var v: V2
    var rot: Float
    var vr: Float
    let type: Int
    let headR: Float
    weak var owner: Snowman?
    var resting = false
    weak var surf: Surface?
    var age: Float = 0
    init(p: V2, v: V2, rot: Float, vr: Float, type: Int, headR: Float, owner: Snowman) {
        self.p = p; self.v = v; self.rot = rot; self.vr = vr; self.type = type; self.headR = headR; self.owner = owner
    }
}

struct Shot {
    enum Kind { case arc, toGlass, fromViewer }
    var kind: Kind
    var p: V2
    var v: V2 = .zero
    var r: Float
    var t: Float = 0
    var T: Float
    var start: V2
    var end: V2
    weak var thrower: Snowman?
    var chain: Int
    var rot: Float = 0
    weak var lock: Snowman?
}

struct Splat { var p: V2; var r: Float; var life: Float; var maxLife: Float; var seed: Float; var vy: Float = 0; var age: Float = 0 }
struct Star { var p: V2; var v: V2; var r: Float; var life: Float; var maxLife: Float; var c: V4 }

final class Project {
    var stage = 0
    var body: Ball?
    var head: Ball?
    var dir: Float
    var targetBody: Float
    var targetHead: Float
    var rolled: Float = 0
    var t: Float = 0
    init(dir: Float, targetBody: Float, targetHead: Float) { self.dir = dir; self.targetBody = targetBody; self.targetHead = targetHead }
}

final class Snowman {
    enum Act { case rise, idle, walk, scoop, windup, recoil, dizzy, carried, air, offstage, fetchHat, build, wave, sink, senko, qing, chew, pounce, shake, pound, nibble, gaze, binky, fly, perch, forage, cache, dive }

    let id: Int
    var x: Float
    var y: Float
    var groundY: Float
    weak var surf: Surface?
    var v = V2(0, 0)
    var bodyR: Float
    var headR: Float
    var hat: Int
    var hatOn = true
    var scarf: Int
    let seed: Float
    static let K: Float = 1.3
    var scale: Float = 1
    var S: Float { scale * Snowman.K }
    var alpha: Float = 1
    var wake: Float = 1

    var side: Float = 1
    var facing = Spring(0, k: 70, d: 13)
    var squash = Spring(1, k: 340, d: 12)
    var headDx = Spring(0, k: 210, d: 10)
    var headDy = Spring(0, k: 230, d: 11)
    var lean = Spring(0, k: 150, d: 10)
    var armF = Spring(-0.45, k: 170, d: 13)
    var armB = Spring(-0.45, k: 170, d: 13)
    var blink: Float = 0
    var blinkTimer: Float = 2
    var squint: Float = 0
    var mouth: Float = 0.6
    var look = V2(0, 0)
    var held: Float = 0
    var tail: Float = 0
    var armsFront = false

    var act: Act = .idle
    var t: Float = 0
    var timer: Float = 2
    var walkTo: Float = 0
    var hopT: Float = -1
    var hopFrom: Float = 0
    var hopTo: Float = 0
    var hopH: Float = 5
    var hopDur: Float = 0.36
    var rest: Float = 0
    var lift: Float = 0
    var target: Target?
    var grudge: Target?
    var chain = 0
    var project: Project?
    var homeTimer: Float = 0
    var lastThrow: Float = -100
    var species: Species = .snowman
    // Kids at a fireworks festival
    var fanUntil: Float = 0
    var fanNext: Float = 0
    var cheerAt: Float = -1
    var senkoT: Float = -1
    var watching: V2?
    var cheerUntil: Float = 0
    var countBeat = 0
    var fanAng: Float = 0
    // Lions
    var gait: Float = 0
    var jaw: Float = 0
    var tailWag: Float = 0
    var nextShake: Float = 0
    var nextChomp: Float = 0
    var rear = Spring(0, k: 80, d: 11)
    // Jade rabbits: ear angles from upright (right, left), nose wiggle, paws (1 up, 2 mallet)
    var earA = Spring(0.2, k: 170, d: 10)
    var earB = Spring(-0.2, k: 170, d: 10)
    var nose: Float = 0
    var prop: Float = 0
    var propAng: Float = 0
    var nextTwitch: Float = 0
    var poundT: Float = -1
    var cakeId: Int?
    var sniffUntil: Float = 0
    var gazeSlot: Float = 1
    // White-eyes
    var flyFrom = V2(0, 0), flyTo = V2(0, 0), flyCtrl = V2(0, 0)
    var flyT: Float = 0, flyDur: Float = 1
    var flySurf: Surface?
    var perching = false
    var flap: Float = 0
    var peck: Float = 0
    var peckN = 0
    var peckT: Float = 0
    var beak: Float = 0
    var nextLook: Float = 0
    var nextSong: Float = 0
    var songUntil: Float = 0
    // Tree frogs
    var croak: Float = 0
    var croakN = 0
    var croakT: Float = 0
    var nextCroak: Float = 0
    var tongue: Float = 0
    var tongueT: Float = -1
    var tongueTgt = V2(0, 0)
    var sheltering = false
    // Squirrels
    var up = Spring(1, k: 140, d: 13)
    var flick: Float = 0
    var flickV: Float = 0
    var stretch: Float = 0
    var cheek: Float = 0
    var nib: Float = 0
    var acornId: Int?
    var nextFlick: Float = 0
    var nextJerk: Float = 0
    var lookSnap = V2(0, 0)
    var caching = false
    var digX: Float = 0
    var witch = false
    /// A squirrel's head, matching drawSquirrel (local, y up).
    var sqHeadLocal: V2 {
        let u = clampf(up.x, 0, 1)
        let a = V2(side * 1.08 * bodyR, 1.3 * bodyR), b = V2(side * 0.28 * bodyR, 2.3 * bodyR * sy)
        return a + (b - a) * u + V2(headDx.x, headDy.x)
    }
    var sqPaws: V2 { world(sqHeadLocal + V2(side * 0.62 * headR, -0.82 * headR)) }
    var sqMouth: V2 { world(sqHeadLocal + V2(side * 1.08 * headR, -0.5 * headR)) }
    var moonUntil: Float = 0
    /// Where a lion's mouth is, rearing included.
    var lionMouth: V2 { headCenter + V2(-side * rear.x * 15 * 0.15 * S + facing.x * headR * 0.3 * S, headR * S * 0.45 - rear.x * 15 * S) }

    init(id: Int, x: Float, surf: Surface, bodyR: Float, headR: Float, hat: Int, scarf: Int) {
        self.id = id; self.x = x; self.surf = surf
        self.bodyR = bodyR; self.headR = headR; self.hat = hat; self.scarf = scarf
        self.seed = rng.r(0, 100)
        let gy = surf.topAt(x) + 1.3
        self.y = gy; self.groundY = gy
        self.side = rng.sign()
    }

    var busy: Bool {
        switch act { case .idle, .walk, .wave: return project != nil; default: return true }
    }
    var standing: Bool {
        switch act { case .carried, .air, .offstage, .rise, .sink, .fly, .perch: return false; default: return true }
    }

    // Local (y up) to world (y down) about the ground contact, matching the shader.
    func world(_ l: V2) -> V2 {
        let c = cos(lean.x), s = sin(lean.x)
        let r = V2(c * l.x - s * l.y, s * l.x + c * l.y)
        return V2(x + r.x * S, y - r.y * S)
    }
    var sy: Float { squash.x }
    var sx: Float { 1 / sqrt(max(squash.x, 0.4)) }
    var bodyCenter: V2 { world(V2(0, bodyR * sy)) }
    var headCenter: V2 { species == .squirrel ? world(sqHeadLocal) : world(V2(headDx.x, 2 * bodyR * sy + headR * 0.72 + headDy.x)) }
    var headTop: V2 { world(V2(headDx.x, 2 * bodyR * sy + headR * 1.6 + headDy.x)) }
    func hand(_ s: Float) -> V2 {
        let ang = s == side ? armF.x : armB.x
        let sh = V2(s * bodyR * sx * 0.62, bodyR * sy * 1.38)
        let L = bodyR * 1.35
        return world(sh + V2(s * cos(ang), sin(ang)) * L)
    }

    /// A kid's hand: arms hang from the shoulders of the yukata (see drawKid).
    func kidHand(_ s: Float) -> V2 {
        let ang = s == side ? armF.x : armB.x
        let a = ang - 0.6
        let sh = V2(s * bodyR * 0.57, 2 * bodyR * sy - 2)
        return world(sh + V2(s * cos(a), sin(a)) * bodyR * 0.95)
    }

    func hits(_ p: V2, pad: Float) -> Bool {
        simd_distance(p, bodyCenter) < bodyR * S + pad || simd_distance(p, headCenter) < headR * S + pad
    }
}

final class Cast {
    unowned let world: World
    var men: [Snowman] = []
    var balls: [Ball] = []
    var hats: [Hat] = []
    var shots: [Shot] = []
    var splats: [Splat] = []
    var stars: [Star] = []
    private var nextId = 1
    private var births: [Float] = []
    private var clock: Float = 0
    private let demo = ProcessInfo.processInfo.environment["CHUXUE_DEMO"] != nil
    private var nextFight: Float = 14
    private var nextBuild: Float = 22
    private var inviteCooldown: Float = 8
    private var still: Float = 0
    private var grabbed: Snowman?
    private var grabOffset = V2(0, 0)
    private var wasOn = false

    static let scarves: [V4] = [
        V4(0.78, 0.13, 0.14, 1), V4(0.93, 0.66, 0.16, 1), V4(0.13, 0.44, 0.30, 1),
        V4(0.16, 0.27, 0.56, 1), V4(0.93, 0.91, 0.84, 1), V4(0.55, 0.20, 0.36, 1),
    ]

    init(world: World) { self.world = world }

    var maxPop: Int {
        guard let s = world.stage else { return 0 }
        let n = Int(clampf(Float(s.n) / 280, 2, 6))
        switch world.scene.species { case .lion: return min(n, 2); case .rabbit, .frog, .squirrel: return min(n, 3); case .mejiro: return min(n + 1, 5); case .magpie: return min(n, 3); default: return n }
    }

    // MARK: Update

    func update(_ dt: Float) {
        clock += dt
        let on = world.settings.snowmen && world.settings.snowing && world.scene.species != nil && world.stage != nil
        if on && !wasOn {
            if let a = world.firstSnowAge {
                births = [26, 36, 47].map { clock + max($0 - a, 0.9) }
            } else {
                births = [0.9, 1.6, 2.3].map { clock + $0 }
            }
            nextFight = clock + (demo ? 5 : 14); nextBuild = clock + (demo ? 4 : 24)
        }
        if !on && wasOn {
            births = []
            for m in men where m.act != .sink { m.act = .sink; m.t = 0; m.project = nil }
            for b in balls { world.stage?.deposit(b.p.x, area: .pi * b.r * b.r * 0.5, width: b.r * 2) }
            balls = []
        }
        wasOn = on

        if on, let first = births.first, clock >= first {
            births.removeFirst()
            if men.count < maxPop { spawnRising() }
        }

        for m in men { updateMan(m, dt) }
        men.removeAll { ($0.act == .sink && $0.t > 1.1) }
        updateBalls(dt)
        updateHats(dt)
        updateShots(dt)
        updateSplats(dt)
        if on { direct(dt) }
        if let path = statePath, clock - lastDump > 0.25 {
            lastDump = clock
            let lines = men.map { m in "\(m.id) \(Int(m.x)) \(Int(m.y)) \(m.act) \(m.project?.stage ?? -1) hat=\(m.hatOn)" }
            let surfs = world.winSurf.values.map { s in "surf \(s.id) x0=\(Int(s.x0)) y=\(Int(s.y)) n=\(s.n) snow=\(Int(s.totalSnow)) maxh=\(String(format: "%.1f", s.h.max() ?? 0)) rank=\(s.rank) vis=\(s.vis.reduce(0) { $0 + Int($1) })" }
            try? (lines + ["balls \(balls.count) shots \(shots.count) splats \(splats.count) clumps \(world.clumps.count)"] + surfs).joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
    /// A new scene: everyone leaves at once (the world is faded out) and new residents arrive.
    func reset() {
        men.removeAll(); balls.removeAll(); hats.removeAll(); shots.removeAll(); splats.removeAll(); stars.removeAll()
        grabbed = nil
        wasOn = false
        nextPound = 5
        nextMoonViewing = clock + 34
    }
    private var nextPound: Float = 5
    /// 赏月: when the rabbits next stop together to look at the moon, and until when.
    private var nextMoonViewing: Float = 34
    private var moonViewing: Float = 0
    private var nextDive: Float = 0
    private var nextForage: Float = 8

    private let statePath = ProcessInfo.processInfo.environment["CHUXUE_STATE"]
    private var lastDump: Float = 0

    private func spawnRising(at x: Float? = nil, bodyR: Float? = nil) {
        guard let s = world.stage else { return }
        let lo = s.x0 + 40, hi = s.x1 - 40
        guard hi > lo else { return }
        var px = x ?? rng.r(lo, hi)
        if x == nil {
            for _ in 0..<12 {
                if men.allSatisfy({ abs($0.x - px) > 120 }) { break }
                px = rng.r(lo, hi)
            }
        }
        let used = Set(men.map { $0.scarf })
        var scarf = rng.i(Cast.scarves.count)
        for _ in 0..<6 where used.contains(scarf) { scarf = rng.i(Cast.scarves.count) }
        let usedHats = men.map { $0.hat }
        var hat = rng.i(5)
        for _ in 0..<4 where usedHats.filter({ $0 == hat }).count > 0 { hat = rng.i(5) }
        let species = world.scene.species ?? .snowman
        var br = bodyR ?? (species == .snowman ? rng.r(9.4, 10.8) : rng.r(8.6, 9.8))
        var hr = species == .snowman ? br * rng.r(0.7, 0.78) : br * rng.r(0.84, 0.9)
        if species == .lion { br = 6.6; hr = rng.r(12.2, 13.2) }
        if species == .rabbit { br = rng.r(6.8, 7.6); hr = br * rng.r(0.9, 0.98) }
        if species == .mejiro { br = rng.r(5.0, 5.5); hr = br * rng.r(0.7, 0.76) }
        if species == .magpie { br = rng.r(6.2, 6.8); hr = br * rng.r(0.6, 0.64) }
        if species == .frog { br = rng.r(7.4, 8.4); hr = br }
        if species == .squirrel { br = rng.r(5.6, 6.2); hr = br * rng.r(0.6, 0.64) }
        let m = Snowman(id: nextId, x: px, surf: s, bodyR: br, headR: hr, hat: species == .snowman ? hat : rng.i(5), scarf: scarf)
        if species != .snowman {
            let styles = Set(men.map { $0.hat })
            for _ in 0..<6 where styles.contains(m.hat) { m.hat = rng.i(5) }
        }
        m.species = species
        m.fanNext = clock + rng.r(2, 8)
        if species == .frog { m.hat = rng.i(2); m.nextCroak = clock + rng.r(3, 9) }
        if species == .squirrel {
            m.hat = men.contains { $0.species == .squirrel && $0.hat == 0 } ? 1 : 0
            m.witch = !men.contains { $0.species == .squirrel && $0.witch } || rng.chance(0.5)
            m.nextFlick = clock + rng.r(1, 3)
        }
        if species == .rabbit {
            let used = Set(men.map { $0.hat })
            m.hat = (0..<3).first { !used.contains($0) } ?? rng.i(3)
            m.nextTwitch = clock + rng.r(1, 4)
        }
        if species == .lion {
            m.hat = men.contains { $0.species == .lion && $0.hat == 0 } ? 1 : 0
            m.nextShake = clock + rng.r(5, 10); m.nextChomp = clock + rng.r(2, 5)
        }
        nextId += 1
        m.act = .rise; m.t = 0; m.scale = 0.05; m.wake = 0
        men.append(m)
        if species == .mejiro || species == .magpie {
            // Birds fly in from off the screen.
            m.hat = rng.i(2)
            m.scale = 1; m.wake = 1; m.alpha = 1
            let fromLeft = rng.chance(0.5)
            m.x = fromLeft ? world.minX - 30 : world.maxX + 30
            m.y = world.minY + rng.r(80, 300)
            let ty = s.topAt(px) + 1.4
            birdFlyTo(m, V2(px, ty), surf: s)
            return
        }
        if species == .snowman { world.burst(V2(px, s.topAt(px)), n: 8, speed: 45, r: 4) }
    }

    // MARK: Director

    private func direct(_ dt: Float) {
        if world.scene.species == .yukata { directKids(dt); return }
        if world.scene.species == .lion { directLions(dt); return }
        if world.scene.species == .rabbit { directRabbits(dt); return }
        if world.scene.species == .mejiro || world.scene.species == .magpie { directBirds(dt); return }
        if world.scene.species == .frog { directFrogs(dt); return }
        if world.scene.species == .squirrel { directSquirrels(dt); return }
        let idle = men.filter { !$0.busy && $0.standing }
        // Fights
        if clock > nextFight {
            nextFight = clock + rng.r(40, 90)
            let pairs = idle.flatMap { a in idle.filter { $0 !== a && $0.surf === a.surf && abs($0.x - a.x) > 60 && abs($0.x - a.x) < 460 }.map { (a, $0) } }
            if let (a, b) = pairs.randomElement(using: &rng) {
                startThrow(a, at: .snowman(b), chain: 0)
            }
        }
        // Building
        if clock > nextBuild {
            nextBuild = clock + rng.r(60, 120)
            let building = men.contains { $0.project != nil }
            if !building, men.count + 0 < maxPop, let s = world.stage, let a = idle.filter({ $0.surf === s }).randomElement(using: &rng) {
                let room = s.x1 - s.x0
                if room > 300 {
                    let dir: Float = a.x - s.x0 < room / 2 ? 1 : -1
                    let br = rng.r(8.6, 10.6)
                    a.project = Project(dir: dir, targetBody: br * Snowman.K, targetHead: br * Snowman.K * rng.r(0.7, 0.78))
                    a.act = .build; a.t = 0
                }
            }
        }
        // Invitation: the cursor rests near a snowman.
        inviteCooldown -= dt
        let c = world.cursor
        let near = men.filter { $0.standing && simd_distance($0.headCenter, c) < 120 }
        if !near.isEmpty && simd_length(world.cursorV) < 45 && !world.playMode { still += dt } else { still = 0 }
        if still > 2.2, inviteCooldown <= 0, let m = near.filter({ !$0.busy }).min(by: { simd_distance($0.headCenter, c) < simd_distance($1.headCenter, c) }) {
            inviteCooldown = 24
            still = 0
            startThrow(m, at: .glass, chain: 0)
        }
    }

    private func startThrow(_ m: Snowman, at target: Target, chain: Int) {
        dlog("startThrow \(m.id) -> \(target) chain \(chain)")
        m.project = nil
        m.target = target
        m.chain = chain
        if case .snowman(let o) = target {
            m.side = o.x >= m.x ? 1 : -1
            if !o.busy && o.standing && o.act != .carried {
                if o.act == .walk { o.hopT = -1; o.lift = 0 }
                o.act = .idle; o.t = 0; o.timer = 3.2
                o.side = m.x >= o.x ? 1 : -1
                o.facing.target = o.side * 0.55
            }
        }
        if case .glass = target { m.side = world.cursor.x >= m.x ? 1 : -1 }
        m.facing.target = m.side * 0.8
        m.act = .scoop; m.t = 0
    }

    // MARK: Snowman

    private func updateMan(_ m: Snowman, _ dt: Float) {
        m.t += dt
        let c = world.cursor
        // Blink
        m.blinkTimer -= dt
        if m.blinkTimer < 0 { m.blink = 1; m.blinkTimer = rng.r(2.2, 5.5) }
        m.blink = max(m.blink - dt * 9, 0)
        m.squint = max(m.squint - dt * 1.4, 0)
        m.mouth += (0.6 - m.mouth) * min(dt * 3, 1)

        // Look at the cursor when it is near, else where we face.
        let toC = c - m.headCenter
        let dC = simd_length(toC)
        var lookT = V2(m.facing.x * 0.8, 0)
        if dC < 190 && m.standing { lookT = V2(toC.x / max(dC, 1), -toC.y / max(dC, 1)) }
        if m.species == .snowman, m.standing, let f = world.countdown.focus {
            let d = f - m.headCenter, n = max(simd_length(d), 1)
            lookT = V2(d.x / n, -d.y / n)
        }
        m.look += (lookT - m.look) * min(dt * 8, 1)

        switch m.act {
        case .rise: rise(m, dt)
        case .sink: sink(m, dt)
        case .idle: idle(m, dt)
        case .walk:
            if walk(m, dt) { m.act = .idle; m.timer = rng.r(1.5, 4.5); m.t = 0 }
        case .wave: wave(m, dt)
        case .scoop: scoop(m, dt)
        case .windup: windup(m, dt)
        case .recoil: recoil(m, dt)
        case .dizzy: dizzy(m, dt)
        case .carried: carried(m, dt)
        case .air: air(m, dt)
        case .offstage: offstage(m, dt)
        case .fetchHat: fetchHat(m, dt)
        case .build: build(m, dt)
        case .senko: kidSenko(m, dt)
        case .qing: lionQing(m, dt)
        case .chew: lionChew(m, dt)
        case .pounce: lionPounce(m, dt)
        case .shake: lionShake(m, dt)
        case .pound: rabbitPound(m, dt)
        case .nibble: if m.species == .squirrel { sqEat(m, dt) } else { rabbitNibble(m, dt) }
        case .forage: sqForage(m, dt)
        case .cache: sqCache(m, dt)
        case .dive: sqDive(m, dt)
        case .gaze: rabbitGaze(m, dt)
        case .binky: rabbitBinky(m, dt)
        case .fly: birdFly(m, dt)
        case .perch: birdPerch(m, dt)
        }
        if m.species == .yukata { kidOverlay(m, dt) }
        if m.species == .lion { lionOverlay(m, dt) }
        if m.species == .rabbit { rabbitOverlay(m, dt) }
        if m.species == .mejiro || m.species == .magpie { birdOverlay(m, dt) }
        if m.species == .snowman && world.countdown.running { countdownOverlay(m, dt) }
        if m.species == .frog { frogOverlay(m, dt) }
        if m.species == .squirrel { squirrelOverlay(m, dt) }

        if m.standing && m.act != .walk && m.act != .build { m.lift = max(m.lift - dt * 40, 0) }
        if m.standing { follow(m) }

        // Secondary motion
        let wind = world.wind
        m.tail += ((-m.side * 0.35 - wind * 0.006 - m.v.x * 0.004) - m.tail) * min(dt * 4, 1)
        m.tail += sin(world.time.f * 3.1 + m.seed) * 0.01
        m.facing.step(dt); m.squash.step(dt); m.headDx.step(dt); m.headDy.step(dt)
        m.lean.step(dt); m.armF.step(dt); m.armB.step(dt)
        m.headDx.target = clampf(-m.v.x * 0.012, -3, 3)
    }

    private func follow(_ m: Snowman) {
        guard let s = m.surf, s.alive, let i = s.cell(m.x), s.vis[i] != 0 else {
            fall(m, v: V2(m.v.x, 0)); return
        }
        m.groundY = s.topAt(m.x) + 1.4
        m.y = m.groundY - m.lift
    }

    private func fall(_ m: Snowman, v: V2) {
        m.project = nil
        m.act = .air; m.t = 0; m.v = v; m.surf = nil
        m.hopT = -1
    }

    private func span(_ m: Snowman) -> (Float, Float) {
        guard let s = m.surf, let c = s.cell(m.x) else { return (m.x, m.x) }
        var lo = c, hi = c
        while lo > 0 && s.vis[lo - 1] != 0 { lo -= 1 }
        while hi < s.n - 1 && s.vis[hi + 1] != 0 { hi += 1 }
        let pad: Float = s.kind == .window ? 22 : 18
        return (s.x0 + Float(lo) + pad, s.x0 + Float(hi) - pad)
    }

    private func rise(_ m: Snowman, _ dt: Float) {
        let u = m.t / 1.35
        let e = u < 1 ? 1 + 2.4 * pow(u - 1, 3) + 1.4 * pow(u - 1, 2) : 1
        m.scale = clampf(e, 0.05, 1.12)
        if m.species != .snowman { m.alpha = min(m.t / 0.4, 1) }
        if u > 0.62 && m.wake < 1 {
            if m.wake == 0 {
                if m.species == .snowman { world.burst(m.headCenter, n: 6, speed: 40, r: 3.5) }
                sparkle(m.headTop, n: 5)
            }
            m.wake = min(m.wake + dt * 3.5, 1)
        }
        if u >= 1 {
            m.scale = 1
            m.wake = 1
            m.act = .idle; m.timer = rng.r(0.6, 1.8); m.t = 0
            m.squash.v -= 3
            m.facing.target = 0
        }
    }

    private func sink(_ m: Snowman, _ dt: Float) {
        let u = m.t / 1.0
        m.scale = max(1 - u * u, 0.02)
        m.alpha = max(1 - u * 0.7, 0)
        if m.t < dt * 1.5 && m.species == .snowman { world.burst(m.bodyCenter, n: 6, speed: 30, r: 3.5) }
    }

    private func idle(_ m: Snowman, _ dt: Float) {
        m.timer -= dt
        m.armF.target = -0.45 + sin(world.time.f * 1.3 + m.seed) * 0.06
        m.armB.target = -0.45 + sin(world.time.f * 1.1 + m.seed + 2) * 0.06
        m.squash.target = 1 + sin(world.time.f * 2.0 + m.seed) * 0.012
        m.lean.target = 0
        if m.t > 0.8 { m.facing.target = 0.18 * m.side }
        // Waved at: the cursor sweeps fast nearby.
        if simd_distance(world.cursor, m.headCenter) < 150 && simd_length(world.cursorV) > 700 && rng.chance(dt * 3) {
            m.act = .wave; m.t = 0; return
        }
        // Too close to a neighbour: step aside.
        if m.watching == nil, let o = men.first(where: { $0 !== m && $0.surf === m.surf && abs($0.x - m.x) < 34 && $0.standing && $0.act != .senko }) {
            let (lo, hi) = span(m)
            m.walkTo = clampf(m.x + (m.x >= o.x ? 1 : -1) * 44, lo, hi)
            m.act = .walk; m.t = 0; return
        }
        // Hatless with the hat in reach.
        if !m.hatOn, let h = hats.first(where: { $0.owner === m && $0.resting && $0.surf === m.surf }) {
            m.walkTo = h.p.x; m.act = .fetchHat; m.t = 0; return
        }
        if let g = m.grudge {
            m.grudge = nil
            startThrow(m, at: g, chain: m.chain + 1); return
        }
        guard m.timer <= 0, !(m.species == .rabbit && clock < moonViewing) else { return }
        if let s = m.surf, s.kind == .window {
            m.homeTimer += 1
            if m.homeTimer > 3 { hopOff(m); return }
        }
        let (lo, hi) = span(m)
        guard hi > lo else { m.timer = 2; return }
        var tx = m.x + rng.sign() * rng.r(40, 240)
        if tx < lo || tx > hi { tx = m.x - (tx - m.x) }
        tx = clampf(tx, lo, hi)
        for o in men where o !== m && abs(o.x - tx) < 30 { tx = clampf(tx + (tx > o.x ? 30 : -30), lo, hi) }
        m.walkTo = tx
        m.act = .walk; m.t = 0
    }

    private func hopOff(_ m: Snowman) {
        let (lo, hi) = span(m)
        let goRight = (hi - m.x) < (m.x - lo)
        m.walkTo = goRight ? hi + 40 : lo - 40
        m.side = goRight ? 1 : -1
        m.homeTimer = 0
        m.act = .walk; m.t = 0
    }

    /// Hops toward walkTo. Returns true on arrival.
    @discardableResult
    private func walk(_ m: Snowman, _ dt: Float, hopLen: Float = 16) -> Bool {
        if m.hopT < 0 {
            let dx = m.walkTo - m.x
            if abs(dx) < 1.5 { m.squash.target = 1; return true }
            m.rest -= dt
            m.armF.target = -0.5; m.armB.target = -0.5
            if m.rest > 0 { return false }
            m.side = dx > 0 ? 1 : -1
            m.facing.target = m.side * 0.82
            m.hopFrom = m.x
            m.hopTo = m.x + clampf(dx, -hopLen, hopLen)
            m.hopT = 0
            m.hopH = rng.r(5.4, 8.0) * (abs(dx) < 4 ? 0.5 : 1)
            if m.species == .yukata { m.hopH = rng.r(1.2, 2.0); m.hopDur = 0.24; m.hopTo = m.x + clampf(dx, -7, 7) }
            if m.species == .lion { m.hopH = rng.r(1.5, 3.0); m.hopDur = 0.2; m.hopTo = m.x + clampf(dx, -8, 8) }
            if m.species == .rabbit { m.hopH = rng.r(6, 9) * (abs(dx) < 6 ? 0.5 : 1); m.hopDur = 0.34; m.hopTo = m.x + clampf(dx, -hopLen * 1.4, hopLen * 1.4) }
            if m.species == .mejiro { m.hopH = rng.r(1.8, 2.8); m.hopDur = 0.13; m.hopTo = m.x + clampf(dx, -8, 8) }
            if m.species == .magpie { m.hopH = rng.r(2.6, 4.2); m.hopDur = 0.17; m.hopTo = m.x + clampf(dx, -13, 13) }
            if m.species == .frog { m.hopH = rng.r(10, 16) * (abs(dx) < 10 ? 0.5 : 1); m.hopDur = 0.38; m.hopTo = m.x + clampf(dx, -34, 34) }
            if m.species == .squirrel { m.hopH = rng.r(3.5, 6) * (abs(dx) < 6 ? 0.5 : 1); m.hopDur = 0.21; m.hopTo = m.x + clampf(dx, -24, 24) }
        }
        m.hopT += dt
        let u = m.hopT / m.hopDur
        let ant: Float = 0.2, land: Float = 0.84
        if u < ant {
            m.squash.target = 0.83
            m.v.x = 0
        } else if u < land {
            let s = (u - ant) / (land - ant)
            let nx = mixf(m.hopFrom, m.hopTo, smoothf(s))
            m.v.x = (nx - m.x) / max(dt, 0.001)
            m.x = nx
            m.lift = 4 * m.hopH * s * (1 - s)
            m.squash.target = s < 0.5 ? 1.12 : 1.0
            m.headDy.target = -(1 - 2 * s) * 1.5
            let swing = sin(s * .pi) * 0.5
            m.armF.target = -0.3 + swing; m.armB.target = -0.3 + swing
            m.lean.target = -m.side * 0.06
        } else if m.lift > 0 || m.hopT < m.hopDur + 0.001 {
            if m.lift > 0 {
                m.lift = 0
                m.squash.x = min(m.squash.x, 0.9); m.squash.v -= 2.6
                m.headDy.v -= 25
                m.v.x = 0
                if let s = m.surf, m.species == .snowman {
                    if let i = s.cell(m.x), s.h[i] > 1.2 { s.dig(m.x, width: 8, depth: 0.45) }
                    if rng.chance(0.55) { world.spawnPuff(V2(m.x - m.side * 4, m.groundY - 1), v: V2(-m.side * 12, -10), r: 2.6, life: 0.5, a: 0.55) }
                }
            }
            m.squash.target = 1
            m.lean.target = 0
        }
        if m.hopT >= m.hopDur {
            m.hopT = -1
            m.rest = rng.r(0.03, 0.12)
            // Squirrels go in bursts, stopping dead now and then to sit up and look.
            if m.species == .squirrel { m.rest = rng.chance(0.16) ? rng.r(0.45, 1.1) : rng.r(0, 0.04) }
            // Walked off the edge of a window ledge.
            if let s = m.surf, s.cell(m.x) == nil || s.vis[s.cell(m.x)!] == 0 {
                fall(m, v: V2(m.side * 60, -60)); return false
            }
        }
        return false
    }

    private func wave(_ m: Snowman, _ dt: Float) {
        let away = world.cursor.x >= m.x ? Float(1) : -1
        m.side = away
        m.facing.target = away * 0.35
        m.armF.target = 1.7 + sin(m.t * 16) * 0.45
        m.mouth = 1
        if m.t > 1.3 { m.act = .idle; m.timer = rng.r(1, 2.5); m.t = 0 }
    }

    private func scoop(_ m: Snowman, _ dt: Float) {
        let t = m.t
        if t < 0.38 {
            m.lean.target = -m.side * 0.42
            m.armF.target = -1.25
            m.squash.target = 0.9
        } else if t < 0.5 {
            if m.held == 0 {
                m.held = 2.7
                if let s = m.surf { s.dig(m.x + m.side * 18, width: 10, depth: 1.6) }
                world.spawnPuff(V2(m.x + m.side * 18, m.groundY - 1), v: V2(0, -14), r: 2.5, life: 0.5, a: 0.5)
            }
        } else if t < 0.8 {
            m.lean.target = 0
            m.armF.target = 0.25
            m.squash.target = 1
        } else {
            guard let tg = m.target else { m.act = .idle; m.timer = 1; m.held = 0; return }
            if case .snowman(let o) = tg, !o.standing || o.surf == nil { m.act = .idle; m.timer = 1; m.held = 0; m.target = nil; return }
            m.act = .windup; m.t = 0
        }
    }

    private func windup(_ m: Snowman, _ dt: Float) {
        guard let tg = m.target else { m.act = .idle; return }
        var aim: V2
        switch tg {
        case .snowman(let o): aim = o.bodyCenter + V2(0, -o.bodyR * 0.3)
        case .glass: aim = world.cursor
        }
        m.side = aim.x >= m.x ? 1 : -1
        m.facing.target = m.side * 0.8
        if m.t < 0.42 {
            m.armF.target = 2.55
            m.lean.target = m.side * 0.14
            m.squash.target = 0.95
            m.mouth = 0.2
            return
        }
        // Release
        let from = m.hand(m.side)
        m.held = 0
        m.armF.target = 0.05; m.armF.v -= 26
        m.lean.target = -m.side * 0.18; m.lean.v -= m.side * 2
        m.lastThrow = clock
        switch tg {
        case .snowman:
            aim.x += rng.r(-7, 7)
            let d = aim - from
            let T = clampf(simd_length(d) / 250, 0.5, 1.0)
            let g: Float = 620
            let v = V2(d.x / T, d.y / T - 0.5 * g * T)
            shots.append(Shot(kind: .arc, p: from, v: v, r: 2.7, T: T, start: from, end: aim, thrower: m, chain: m.chain))
        case .glass:
            let T = clampf(simd_distance(aim, from) / 520, 0.42, 0.8)
            shots.append(Shot(kind: .toGlass, p: from, r: 2.7, T: T, start: from, end: aim, thrower: m, chain: m.chain))
        }
        m.target = nil
        m.act = .idle; m.timer = rng.r(0.8, 1.6); m.t = 0
    }

    private func recoil(_ m: Snowman, _ dt: Float) {
        m.squint = 1
        m.mouth = -0.6
        if m.t > 0.75 {
            m.act = .idle; m.t = 0; m.timer = rng.r(0.3, 0.9)
            m.lean.target = 0
        }
    }

    private func dizzy(_ m: Snowman, _ dt: Float) {
        m.lean.target = sin(m.t * 11) * 0.14
        m.squint = 0.7
        m.mouth = -0.4
        if Int(m.t * 6) != Int((m.t - dt) * 6) { sparkle(m.headTop + V2(0, -4), n: 1, warm: true) }
        if m.t > 1.4 { m.act = .idle; m.t = 0; m.timer = rng.r(0.5, 1.2); m.lean.target = 0 }
    }

    private func carried(_ m: Snowman, _ dt: Float) {
        let target = world.cursor - grabOffset
        let old = V2(m.x, m.y)
        let np = old + (target - old) * min(dt * 22, 1)
        m.v = (np - old) / max(dt, 0.001)
        m.x = np.x; m.y = np.y
        m.lean.target = clampf(-m.v.x * 0.0022, -0.9, 0.9)
        m.armF.target = 1.2 + sin(m.t * 18) * 0.5
        m.armB.target = 1.2 + sin(m.t * 18 + 1.6) * 0.5
        m.squash.target = 1.06
        m.mouth = -1
        m.blink = 0
    }

    private func air(_ m: Snowman, _ dt: Float) {
        let y0 = m.y
        m.v.y += 1000 * dt
        m.v.x *= (1 - 0.3 * dt)
        m.x += m.v.x * dt
        m.y += m.v.y * dt
        m.lean.target = clampf(m.v.x * 0.0011, -0.8, 0.8)
        m.armF.target = 1.4; m.armB.target = 1.4
        m.mouth = -1
        if m.v.y > 0, let (s, t) = world.landing(x: m.x, y0: y0 - 2, y1: m.y + 1) {
            let impact = m.v.y
            m.surf = s
            m.y = t + 1.1; m.groundY = m.y; m.lift = 0
            m.squash.x = clampf(1 - impact * 0.0007, 0.62, 0.9); m.squash.v = -2
            m.headDy.v -= impact * 0.08
            s.dig(m.x, width: 16, depth: min(impact * 0.004, 2.2))
            world.burst(V2(m.x, t), n: 7 + Int(impact / 150), speed: 40 + impact * 0.06, r: 4)
            if impact > 520 && m.hatOn && m.species == .snowman && rng.chance(0.6) { knockHat(m, dir: m.v.x >= 0 ? 1 : -1) }
            m.v = .zero
            m.lean.target = 0
            m.act = impact > 300 ? .dizzy : .idle
            m.t = 0; m.timer = rng.r(0.6, 1.4)
            return
        }
        if m.y > world.maxY + 60 || m.x < world.minX - 120 || m.x > world.maxX + 120 {
            m.act = .offstage; m.t = 0
        }
    }

    private func offstage(_ m: Snowman, _ dt: Float) {
        m.alpha = 0
        guard m.t > 2.5, let s = world.stage else { return }
        let lo = s.x0 + 40, hi = s.x1 - 40
        guard hi > lo else { return }
        m.x = rng.r(lo, hi)
        m.surf = s
        m.alpha = 1
        m.scale = 0.05; m.wake = 0; m.v = .zero
        m.y = s.topAt(m.x) + 1.1; m.groundY = m.y
        m.act = .rise; m.t = 0
        if m.species == .snowman { world.burst(V2(m.x, s.topAt(m.x)), n: 8, speed: 45, r: 4) } else { m.alpha = 0 }
    }

    private func fetchHat(_ m: Snowman, _ dt: Float) {
        guard let h = hats.first(where: { $0.owner === m && $0.resting }) else { m.act = .idle; m.timer = 1; return }
        m.walkTo = h.p.x - m.side * 2
        if walk(m, dt) || abs(h.p.x - m.x) < 5 {
            m.hatOn = true
            hats.removeAll { $0 === h }
            m.squash.v -= 3
            sparkle(m.headTop, n: 2)
            m.act = .idle; m.timer = rng.r(0.8, 2); m.t = 0
        }
    }

    // MARK: Building a snowman

    private func build(_ m: Snowman, _ dt: Float) {
        guard let p = m.project, let s = m.surf else { m.act = .idle; m.project = nil; return }
        p.t += dt
        let (lo, hi) = span(m)
        switch p.stage {
        case 0:  // scoop a starter ball for the body
            m.side = p.dir; m.facing.target = p.dir * 0.8
            if m.t < 0.4 { m.lean.target = -p.dir * 0.42; m.armF.target = -1.2; m.armB.target = -1.0; m.squash.target = 0.9 }
            else {
                let bp = V2(m.x + p.dir * (m.bodyR * Snowman.K + 5), 0)
                let b = Ball(p: bp, r: 3.2, surf: s)
                b.p.y = s.topAt(bp.x) - b.r + 0.8
                s.dig(bp.x, width: 8, depth: 1.2)
                balls.append(b); p.body = b
                m.lean.target = 0; m.armF.target = -0.2; m.armB.target = -0.2; m.squash.target = 1
                p.stage = 1; m.t = 0; p.rolled = 0
            }
        case 1, 3:  // push a ball, growing it from the snow beneath
            guard let b = (p.stage == 1 ? p.body : p.head) else { cancel(m); return }
            let goal = p.stage == 1 ? p.targetBody : p.targetHead
            m.armF.target = -0.15; m.armB.target = -0.15
            let ahead = b.p.x + p.dir * 30
            if ahead > hi || ahead < lo { p.dir = -p.dir }
            m.walkTo = b.p.x - p.dir * (m.bodyR * Snowman.K * m.sx + b.r + 1.5)
            if abs(m.walkTo - m.x) > 4 && (m.walkTo - m.x) * p.dir < 0 {
                walk(m, dt)  // walking around to the pushing side
            } else {
                m.walkTo = m.x + p.dir * 12
                let x0 = m.x
                walk(m, dt, hopLen: 13)
                let moved = m.x - x0
                let contact = m.x + p.dir * (m.bodyR * Snowman.K * m.sx + b.r + 1.5)
                if (contact - b.p.x) * p.dir > 0 {
                    let dx = contact - b.p.x
                    b.p.x = contact
                    b.rot += dx / max(b.r, 1)
                    if b.r < goal {
                        let got = s.dig(b.p.x + p.dir * b.r * 0.5, width: 5, depth: abs(dx) * 0.95)
                        b.r = sqrt(b.r * b.r + got * 1.15 / .pi)
                    }
                    p.rolled += abs(moved)
                }
                b.p.y = s.topAt(b.p.x) - b.r + min(b.r * 0.12, 1.2)
            }
            if b.r >= goal - 0.05 || p.rolled > 520 {
                if p.stage == 1 { p.stage = 2; m.t = 0; p.dir = -p.dir }
                else { p.stage = 4; m.t = 0 }
            }
        case 2:  // step away and scoop the head ball
            guard let body = p.body else { cancel(m); return }
            let spot = clampf(body.p.x + p.dir * (body.r + 46), lo, hi)
            if abs(spot - body.p.x) < body.r + 30 { p.dir = -p.dir }
            m.walkTo = spot
            if walk(m, dt) {
                m.side = p.dir; m.facing.target = p.dir * 0.8
                let bp = V2(m.x + p.dir * (m.bodyR * Snowman.K + 5), 0)
                let b = Ball(p: bp, r: 3.0, surf: s)
                b.p.y = s.topAt(bp.x) - b.r + 0.8
                s.dig(bp.x, width: 8, depth: 1.0)
                balls.append(b); p.head = b
                m.squash.v -= 2
                p.stage = 3; m.t = 0; p.rolled = 0
            }
        case 4:  // go to the head ball and pick it up
            guard let head = p.head, let body = p.body else { cancel(m); return }
            let side: Float = body.p.x > head.p.x ? -1 : 1
            m.walkTo = head.p.x + side * (m.bodyR * Snowman.K * m.sx + head.r + 1)
            if walk(m, dt) {
                m.side = -side; m.facing.target = -side * 0.6
                m.armF.target = 1.35; m.armB.target = 1.35
                head.carried = true
                p.stage = 5; m.t = 0
            }
        case 5:  // carry it over the head to the body
            guard let head = p.head, let body = p.body else { cancel(m); return }
            let raise = smoothf(m.t / 0.45)
            let side: Float = m.x < body.p.x ? -1 : 1
            m.walkTo = body.p.x + side * (body.r + m.bodyR * Snowman.K * m.sx + 3)
            m.armF.target = 1.4; m.armB.target = 1.4
            let above = m.headTop + V2(0, -head.r + 2)
            head.p += (above - head.p) * min(dt * 12 * max(raise, 0.2), 1)
            head.rot += dt * 0.5
            if m.t > 0.45 && walk(m, dt) {
                m.side = -side; m.facing.target = -side * 0.5
                p.stage = 6; m.t = 0
            }
        case 6:  // set the head on the body
            guard let head = p.head, let body = p.body else { cancel(m); return }
            let u = smoothf(m.t / 0.55)
            let onTop = V2(body.p.x, body.p.y - body.r * 0.94 - head.r * 0.92)
            let from = m.headTop + V2(0, -head.r + 2)
            head.p = mix(from, onTop, t: u) + V2(0, -sin(u * .pi) * 8)
            m.lean.target = m.side * -0.12 * u
            if m.t > 0.6 {
                head.p = onTop
                head.carried = false
                m.armF.target = -0.3; m.armB.target = -0.45; m.lean.target = 0
                p.stage = 7; m.t = 0
            }
        case 7:  // two pats, then it wakes
            guard let head = p.head, let body = p.body else { cancel(m); return }
            m.facing.target = m.side * 0.6
            m.armF.target = 0.6 + max(sin(m.t * 14), 0) * 0.5
            if m.t > 0.9 {
                let n = Snowman(id: nextId, x: body.p.x, surf: s, bodyR: body.r / Snowman.K, headR: head.r / Snowman.K, hat: rng.i(5), scarf: rng.i(Cast.scarves.count))
                nextId += 1
                n.wake = 0; n.scale = 1
                n.act = .rise; n.t = 0.82
                n.side = -m.side
                n.squash.x = 0.95
                men.append(n)
                balls.removeAll { $0 === head || $0 === body }
                sparkle(n.headTop, n: 7)
                world.burst(n.headCenter, n: 6, speed: 35, r: 3)
                m.project = nil
                m.act = .wave; m.t = 0
            }
        default:
            cancel(m)
        }
    }

    private func cancel(_ m: Snowman) {
        if let p = m.project { p.head?.carried = false }
        m.project = nil
        m.act = .idle; m.timer = 1; m.t = 0
    }

    // MARK: Balls, hats, shots, splats

    private func updateBalls(_ dt: Float) {
        let active = Set(men.compactMap { $0.project }.flatMap { [$0.body, $0.head].compactMap { $0.map(ObjectIdentifier.init) } })
        for b in balls {
            b.age += dt
            if let s = b.surf, s.alive, !b.carried {
                if s.cell(b.p.x) == nil { b.surf = nil }
                else if !active.contains(ObjectIdentifier(b)) {
                    if b.age > 45 { b.r -= dt * 0.12; s.deposit(b.p.x, area: dt * 0.6 * b.r, width: b.r * 2) }
                    // Head resting on an abandoned body stays on top.
                    if let under = balls.first(where: { $0 !== b && abs($0.p.x - b.p.x) < 0.5 && $0.p.y > b.p.y }) {
                        b.p.y = under.p.y - under.r * 0.94 - b.r * 0.92
                    } else { b.p.y = s.topAt(b.p.x) - b.r + min(b.r * 0.12, 1.2) }
                }
            } else if !b.carried {
                b.p.y += dt * 260
                if let (s, t) = world.landing(x: b.p.x, y0: b.p.y - 6, y1: b.p.y + b.r) {
                    s.deposit(b.p.x, area: .pi * b.r * b.r * 0.8, width: b.r * 2.4)
                    world.burst(V2(b.p.x, t), n: 5, speed: 40, r: b.r * 0.6)
                    b.r = 0
                }
                if b.p.y > world.maxY + 40 { b.r = 0 }
            }
        }
        balls.removeAll { $0.r < 1.2 }
    }

    private func knockHat(_ m: Snowman, dir: Float) {
        guard m.hatOn, m.hat > 0 else { return }
        m.hatOn = false
        let top = m.headTop
        hats.append(Hat(p: top, v: V2(dir * rng.r(60, 140), -rng.r(160, 250)), rot: m.lean.x, vr: dir * rng.r(5, 11),
                        type: m.hat, headR: m.headR, owner: m))
    }

    private func updateHats(_ dt: Float) {
        for h in hats {
            h.age += dt
            if h.resting {
                if let s = h.surf, s.alive, s.cell(h.p.x) != nil { h.p.y = s.topAt(h.p.x) + 0.6 } else { h.resting = false }
                h.rot += (0 - h.rot) * min(dt * 6, 1)
                continue
            }
            let y0 = h.p.y
            h.v.y += 700 * dt
            h.p += h.v * dt
            h.rot += h.vr * dt
            if h.v.y > 0, let (s, t) = world.landing(x: h.p.x, y0: y0 - 2, y1: h.p.y + 1, includeGround: true) {
                h.p.y = t + 0.6; h.resting = true; h.surf = s
                h.rot = remainder(h.rot, 2 * .pi) * 0.25
                world.burst(V2(h.p.x, t), n: 3, speed: 25, r: 2.5)
            }
        }
        hats.removeAll { $0.p.y > world.maxY + 60 || $0.owner == nil || ($0.owner?.hatOn ?? true) && $0.resting }
    }

    private func updateShots(_ dt: Float) {
        var i = 0
        while i < shots.count {
            var s = shots[i]
            s.t += dt
            var done = false
            switch s.kind {
            case .arc:
                let y0 = s.p.y
                s.v.y += 620 * dt
                s.p += s.v * dt
                s.rot += dt * 9
                for m in men where m.standing && (m !== s.thrower || s.t > 0.3) {
                    if m.hits(s.p, pad: s.r) {
                        hit(m, from: s.p, dir: s.v.x >= 0 ? 1 : -1, by: s.thrower.map { .snowman($0) }, chain: s.chain)
                        done = true; break
                    }
                }
                if !done, s.v.y > 0, let (surf, t) = world.landing(x: s.p.x, y0: y0, y1: s.p.y + s.r) {
                    surf.deposit(s.p.x, area: .pi * s.r * s.r, width: 6)
                    world.burst(V2(s.p.x, t), n: 6, speed: 45, r: 3)
                    done = true
                }
                if s.p.y > world.maxY + 30 { done = true }
            case .toGlass:
                let u = min(s.t / s.T, 1)
                let base = mix(s.start, s.end, t: u)
                s.p = base + V2(0, -sin(u * .pi) * min(simd_distance(s.start, s.end) * 0.35, 120))
                s.r = 2.7 * (1 + 5.2 * u * u * u)
                s.rot += dt * 7
                if u >= 1 {
                    splats.append(Splat(p: s.end, r: rng.r(40, 48), life: 5.5, maxLife: 5.5, seed: rng.r(0, 100)))
                    world.burst(s.end, n: 16, speed: 120, r: 6, up: 1)
                    done = true
                }
            case .fromViewer:
                if let m = s.lock, m.standing { s.end = m.bodyCenter + V2(0, -m.bodyR * 0.25 * Snowman.K) }
                let u = min(s.t / s.T, 1)
                let e = 1 - (1 - u) * (1 - u)
                s.p = mix(s.start, s.end, t: e) + V2(0, -sin(u * .pi) * 70)
                s.r = 5.2 * (1 + 2.6 * (1 - u) * (1 - u))
                s.rot += dt * 10
                if u >= 1 { userImpact(s.end); done = true }
            }
            if done { shots.swapAt(i, shots.count - 1); shots.removeLast() } else { shots[i] = s; i += 1 }
        }
    }

    private func hit(_ m: Snowman, from p: V2, dir: Float, by: Target?, chain: Int) {
        dlog("hit \(m.id) by \(String(describing: by)) chain \(chain)")
        world.burst(p, n: 9, speed: 60, r: 3.4, up: 1)
        m.project.map { _ in cancel(m) }
        if case .carried = m.act { return }
        m.held = 0
        m.lean.v += dir * -7 * (m.side == dir ? 1 : 1)
        m.lean.target = 0
        m.squash.v -= 4
        m.headDx.v += dir * 55
        if m.hatOn && rng.chance(0.5) { knockHat(m, dir: dir) }
        m.act = .recoil; m.t = 0
        m.side = -dir
        m.facing.target = -dir * 0.7
        if let by {
            let p: Float = 0.92 - Float(chain) * 0.18
            if rng.chance(p) { m.grudge = by; m.chain = chain }
        }
    }

    func surfaceCarried(_ s: Surface, dx: Float, dy: Float, jolt: Float) {
        for m in men where m.surf === s {
            m.x += dx; m.walkTo += dx
            m.groundY += dy
            if m.standing { m.y += dy }
            if jolt > 60 { m.squash.v -= min(jolt / 120, 4); m.lean.v -= clampf(dx * 0.05, -2.2, 2.2) }
        }
        for b in balls where b.surf === s { b.p.x += dx; b.p.y += dy }
        for h in hats where h.surf === s && h.resting { h.p.x += dx; h.p.y += dy }
    }

    func surfaceShed(_ s: Surface, velocity: V2, fraction: Float = 1) {
        if s.kind == .window && fraction < 0.4 { return }
        for m in men where m.surf === s && m.standing {
            if s.kind == .dock || s.kind == .ground {
                m.squash.v -= 3; m.lift = 0
                if m.act == .idle { m.headDy.v -= 40 }
            } else {
                // The window is yanked out from under it: it keeps the window's way, and the jolt pops it up.
                fall(m, v: V2(velocity.x * 0.32, min(velocity.y, 0) * 0.3 - 110 - abs(velocity.x) * 0.12))
            }
        }
        for b in balls where b.surf === s && s.kind == .window { b.surf = nil }
        for h in hats where h.surf === s && s.kind == .window { h.resting = false; h.v = V2(velocity.x * 0.4, -60) }
    }

    func startle() {
        for m in men where m.standing && m.act == .idle {
            m.squash.v -= 4
            m.headDy.v -= 60
            m.squint = 0.5
        }
    }

    private func updateSplats(_ dt: Float) {
        for i in splats.indices {
            splats[i].age += dt
            splats[i].life -= dt
            if splats[i].age > 0.9 { splats[i].vy = min(splats[i].vy + dt * 5, 9); splats[i].p.y += splats[i].vy * dt }
        }
        splats.removeAll { $0.life <= 0 }
        for i in stars.indices {
            stars[i].life -= dt
            stars[i].p += stars[i].v * dt
            stars[i].v *= (1 - min(dt * 2, 0.5))
        }
        stars.removeAll { $0.life <= 0 }
    }

    private func sparkle(_ p: V2, n: Int, warm: Bool = false) {
        for _ in 0..<n {
            let a = rng.r(-.pi, 0)
            let sp = rng.r(20, 60)
            let c = warm ? V4(1, 0.85, 0.45, 1) : V4(0.9, 0.96, 1, 1)
            stars.append(Star(p: p + V2(rng.r(-6, 6), rng.r(-4, 4)), v: V2(cos(a) * sp, sin(a) * sp), r: rng.r(2.5, 4.5), life: rng.r(0.5, 0.9), maxLife: 0.9, c: c))
        }
    }

    func startle(at p: V2) {
        for m in men where m.standing && simd_distance(m.bodyCenter, p) < 260 {
            m.squash.v -= 3; m.headDy.v += 30; m.mouth = -1
        }
    }

    private func lit(_ m: Snowman) -> V4 {
        guard world.fireworks.active || world.fireworks.showing || world.fireworks.senko != nil || world.newYear.active || world.midAutumn.active || world.autumn.halloween else { return .zero }
        // (white-eyes and others take no scene light)
        let l = world.fireworks.light(at: m.headCenter + V2(0, -30)) + world.newYear.light(at: m.headCenter) + world.midAutumn.light(at: m.headCenter) + world.autumn.light(at: m.headCenter)
        return V4(min(l.x, 1.2), min(l.y, 1.2), min(l.z, 1.2), 0)
    }

    // MARK: Input

    func hitTest(_ p: V2) -> Snowman? {
        men.first { $0.standing && $0.alpha > 0.5 && $0.wake > 0.5 && $0.hits(p, pad: 3) }
            ?? men.first { ($0.act == .air) && $0.hits(p, pad: 3) }
    }

    func grab(at p: V2) -> Bool {
        guard let m = hitTest(p) else { return false }
        dlog("grab \(m.id)")
        cancel(m)
        if let pr = m.project { pr.head?.carried = false }
        grabbed = m
        grabOffset = p - V2(m.x, m.y)
        m.act = .carried; m.t = 0
        m.surf = nil; m.lift = 0
        m.held = 0
        return true
    }

    var dragging: Bool { grabbed != nil }

    func release() {
        guard let m = grabbed else { return }
        grabbed = nil
        let v = world.cursorV
        let len = simd_length(v)
        let vv = len > 1500 ? v / len * 1500 : v
        m.act = .air; m.t = 0; m.v = vv
    }

    func userThrow(at p: V2) {
        dlog("userThrow \(p)")
        guard let sc = world.desk.screens.first(where: { $0.contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) }) else { return }
        let start = V2(p.x * 0.55 + Float(sc.midX) * 0.45, Float(sc.maxY) + 40)
        let d = simd_distance(start, p)
        var shot = Shot(kind: .fromViewer, p: start, r: 14, T: clampf(0.26 + d / 2600, 0.3, 0.55), start: start, end: p, thrower: nil, chain: 0)
        let near = men.filter { $0.standing && $0.wake > 0.5 }.min { simd_distance($0.bodyCenter, p) < simd_distance($1.bodyCenter, p) }
        if let m = near, simd_distance(m.bodyCenter, p) < 30 * Snowman.K + 18 || simd_distance(m.headCenter, p) < 24 * Snowman.K {
            shot.lock = m
        }
        shots.append(shot)
    }

    private func userImpact(_ p: V2) {
        dlog("userImpact \(p) men \(men.map { ($0.id, Int($0.x), Int($0.y), $0.standing) })")
        if let m = men.first(where: { $0.standing && $0.hits(p, pad: 7) }) {
            hit(m, from: p, dir: p.x < m.x ? 1 : -1, by: .glass, chain: 0)
            return
        }
        if let b = balls.first(where: { simd_distance($0.p, p) < $0.r + 6 }) {
            for _ in 0..<Int(max(b.r, 3)) { world.spawnClump(b.p + V2(rng.r(-b.r, b.r), rng.r(-b.r, b.r) * 0.6), v: V2(rng.r(-90, 90), rng.r(-200, -40)), r: rng.r(1.2, 2.6)) }
            world.burst(b.p, n: 10, speed: 70, r: 4)
            for m in men where m.project?.body === b || m.project?.head === b { cancel(m); m.squint = 1; m.grudge = .glass; m.act = .recoil; m.t = 0 }
            b.r = 0
            return
        }
        if let h = hats.first(where: { simd_distance($0.p, p) < 10 }) {
            h.resting = false; h.v = V2(rng.r(-120, 120), -rng.r(200, 300)); h.vr = rng.r(-10, 10)
            world.burst(p, n: 6, speed: 50, r: 3)
            return
        }
        for s in world.surfaces where s.kind != .ground {
            guard let i = s.cell(p.x), s.vis[i] != 0 else { continue }
            let top = s.top(i)
            if p.y > top - 9 && p.y < s.y + s.base[i] + 5 {
                let got = s.dig(p.x, width: 22, depth: 5)
                let n = Int(min(got / 5, 14))
                for _ in 0..<n {
                    world.spawnClump(V2(p.x + rng.r(-9, 9), top + rng.r(0, 3)), v: V2(rng.r(-110, 110), rng.r(-230, -80)), r: rng.r(1.2, 2.8))
                }
                world.burst(V2(p.x, top), n: 12, speed: 75, r: 4.5, up: 1)
                return
            }
        }
        world.burst(p, n: 12, speed: 65, r: 4.2, up: 1)
        for _ in 0..<5 { world.spawnClump(p + V2(rng.r(-4, 4), rng.r(-4, 4)), v: V2(rng.r(-70, 70), rng.r(-120, 10)), r: rng.r(1.1, 2.4)) }
    }

    // MARK: Emit

    func emit(back: inout [SpriteGPU], figures: inout [FigureGPU], front: inout [SpriteGPU], glass: inout [SpriteGPU]) {
        let fade = world.fade
        for m in men where m.alpha > 0.01 {
            if m.standing || m.act == .rise || m.act == .sink {
                let w = m.bodyR * 1.25 * m.S * (1 - min(m.lift / 26, 0.5))
                back.append(sprite(.shadow, V2(m.x, m.groundY + 0.2), r: w, a: 0.26 * m.alpha * fade, w: 0.3, c: V4(0.16, 0.22, 0.38, 1)))
            }
        }
        for b in balls {
            if !b.carried, b.surf != nil {
                back.append(sprite(.shadow, V2(b.p.x, b.p.y + b.r - 0.4), r: b.r * 1.15, a: 0.22 * fade, w: 0.3, c: V4(0.16, 0.22, 0.38, 1)))
            }
        }
        for m in men where m.alpha > 0.01 {
            let hatType: Float = (m.hatOn && m.hat > 0) ? Float(m.hat) : 0
            if m.species == .squirrel {
                figures.append(FigureGPU(
                    f0: V4(m.x, m.y, m.S, m.alpha * fade),
                    f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                    f2: V4(m.headDy.x, m.flick, m.up.x, m.blink),
                    f3: V4(m.look.x, m.look.y, m.stretch, m.side),
                    f4: V4(Float(m.hat), 6, world.autumn.halloween && m.witch ? 1 : 0, 0),
                    f5: V4(m.seed, m.cheek, m.squint, m.wake),
                    f6: V4(m.bodyR, m.headR, m.prop, m.nib),
                    f7: lit(m)))
                continue
            }
            if m.species == .frog {
                let tl = V2((m.tongueTgt.x - m.x) / m.S, (m.y - m.tongueTgt.y) / m.S)
                figures.append(FigureGPU(
                    f0: V4(m.x, m.y, m.S, m.alpha * fade),
                    f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                    f2: V4(m.headDy.x, m.croak, m.tongue, m.blink),
                    f3: V4(m.look.x, m.look.y, 0, m.side),
                    f4: V4(Float(m.hat), 5, 0, 0),
                    f5: V4(m.seed, m.lift > 2 || m.act == .air || m.act == .carried ? 1 : 0, m.squint, m.wake),
                    f6: V4(m.bodyR, m.headR, m.tongue > 0.01 ? tl.x : 0, m.tongue > 0.01 ? tl.y : 0),
                    f7: lit(m)))
                continue
            }
            if m.species == .mejiro || m.species == .magpie {
                let flying: Float = (m.act == .fly || m.act == .carried || m.act == .air || (m.act == .perch && m.species == .magpie)) ? 1 : 0
                figures.append(FigureGPU(
                    f0: V4(m.x, m.y, m.S, m.alpha * fade),
                    f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                    f2: V4(m.headDy.x, m.flap, flying, m.blink),
                    f3: V4(m.look.x, m.look.y, m.peck, m.side),
                    f4: V4(Float(m.hat), Float(m.species.rawValue), 0, 0),
                    f5: V4(m.seed, m.tail, m.squint, m.wake),
                    f6: V4(m.bodyR, m.headR, 0, m.beak),
                    f7: lit(m)))
                continue
            }
            if m.species == .rabbit {
                figures.append(FigureGPU(
                    f0: V4(m.x, m.y, m.S, m.alpha * fade),
                    f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                    f2: V4(m.headDy.x, m.earA.x, m.earB.x, m.blink),
                    f3: V4(m.look.x, m.look.y, m.prop, m.side),
                    f4: V4(Float(m.hat), 3, 0, 0),
                    f5: V4(m.seed, m.propAng, m.squint, m.wake),
                    f6: V4(m.bodyR, m.headR, 0, m.nose),
                    f7: lit(m)))
                continue
            }
            if m.species == .lion {
                emitScroll(m, front: &front, fade: fade)
                figures.append(FigureGPU(
                    f0: V4(m.x, m.y, m.S, m.alpha * fade),
                    f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                    f2: V4(m.headDy.x, m.gait, m.rear.x, m.blink),
                    f3: V4(m.look.x, m.look.y, 0, m.side),
                    f4: V4(Float(m.hat), 2, 0, 0),
                    f5: V4(m.seed, m.tailWag, m.squint, m.wake),
                    f6: V4(m.bodyR, m.headR, 0, m.jaw),
                    f7: lit(m)))
                continue
            }
            figures.append(FigureGPU(
                f0: V4(m.x, m.y, m.S, m.alpha * fade),
                f1: V4(m.facing.x, m.squash.x, m.lean.x, m.headDx.x),
                f2: V4(m.headDy.x, m.side > 0 ? m.armF.x : m.armB.x, m.side > 0 ? m.armB.x : m.armF.x, m.blink),
                f3: V4(m.look.x, m.look.y, m.held, m.side),
                f4: V4(m.species == .snowman ? hatType : Float(m.hat), Float(m.species.rawValue), Float(m.scarf), 0),
                f5: V4(m.seed, m.species == .snowman ? m.tail : m.fanAng, m.squint, m.wake),
                f6: V4(m.bodyR, m.headR, m.armsFront ? 1 : 0, m.mouth),
                f7: lit(m)))
        }
        for h in hats {
            figures.append(FigureGPU(
                f0: V4(h.p.x, h.p.y, Snowman.K, fade), f1: V4(0, 1, h.rot, 0), f2: .zero, f3: .zero,
                f4: V4(Float(h.type), h.rot, -1, 1), f5: V4(0, 0, 0, 1), f6: V4(10, h.headR, 0, 0)))
        }
        for b in balls {
            front.append(sprite(.ball, b.p, r: b.r, a: fade, rot: b.rot, seed: b.seed, w: 0))
        }
        for s in shots {
            switch s.kind {
            case .arc: front.append(sprite(.ball, s.p, r: s.r, a: fade, rot: s.rot, seed: 3, w: 0.08))
            case .toGlass, .fromViewer: glass.append(sprite(.ball, s.p, r: s.r, a: fade, rot: s.rot, seed: 5, w: 0.08))
            }
        }
        for st in stars {
            let k = st.life / st.maxLife
            back.append(sprite(.star, st.p, r: st.r * (0.6 + 0.4 * k), a: k * fade, rot: 0.4, c: st.c))
        }
        for sp in splats {
            let u = min(sp.age / 0.16, 1)
            let pop = 1 + 0.12 * sin(u * .pi) * (1 - u)
            let grow = (0.5 + 0.5 * (1 - (1 - u) * (1 - u))) * pop
            let a = min(sp.life / 1.4, 1) * fade
            let slide = pow(max(sp.age - 1.4, 0), 1.6) * 2.2
            glass.append(sprite(.splat, sp.p + V2(0, slide), r: sp.r * grow, a: a, rot: 0, seed: sp.seed, w: min(sp.age * 0.6, 1)))
        }
        if world.playMode && world.scene.hasSnowmen {
            glass.append(sprite(.ball, world.cursor + V2(11, 13), r: 5.2, a: fade, rot: Float(world.time) * 0.5, seed: 9, w: 0.06))
        }
    }
}

extension Double { var f: Float { Float(self) } }

let debugLog = ProcessInfo.processInfo.environment["CHUXUE_DEMO"] != nil
@inline(__always) func dlog(_ s: @autoclosure () -> String) { if debugLog { FileHandle.standardError.write((s() + "\n").data(using: .utf8)!) } }

@inline(__always) func mix(_ a: V2, _ b: V2, t: Float) -> V2 { a + (b - a) * t }

// MARK: - Kids at a fireworks festival

extension Cast {
    fileprivate func directKids(_ dt: Float) {
        let idle = men.filter { $0.standing && $0.act == .idle && $0.watching == nil }
        let free = men.filter { $0.standing && [.idle, .walk, .wave].contains($0.act) && $0.watching == nil }
        if clock > nextBuild {
            nextBuild = clock + rng.r(35, 70)
            if !men.contains(where: { $0.act == .senko }), let a = idle.randomElement(using: &rng) {
                a.act = .senko; a.senkoT = 0; a.t = 0
                let (lo, hi) = span(a)
                let others = free.filter { $0 !== a && $0.surf === a.surf }.sorted { abs($0.x - a.x) < abs($1.x - a.x) }.prefix(2)
                for (i, o) in others.enumerated() {
                    let sideOf: Float = i == 0 ? (o.x < a.x ? -1 : 1) : (others.first!.x < a.x ? 1 : -1)
                    o.watching = a.kidHand(-a.side)
                    o.walkTo = clampf(a.x + sideOf * rng.r(36, 42) * Float(i + 1), lo, hi)
                    o.act = .walk; o.t = 0; o.hopT = -1; o.lift = 0
                }
            }
        }
        // The pointer rests by a kid: it waves.
        inviteCooldown -= dt
        let c = world.cursor
        let near = men.filter { $0.standing && $0.act == .idle && simd_distance($0.headCenter, c) < 110 }
        if !near.isEmpty && simd_length(world.cursorV) < 45 && !world.playMode { still += dt } else { still = 0 }
        if still > 1.6, inviteCooldown <= 0, let m = near.first {
            inviteCooldown = 10; still = 0
            m.act = .wave; m.t = 0
        }
    }

    /// A big shell: the kids cheer, each a beat apart.
    func cheer() {
        let kids = men.filter { $0.species == .yukata && $0.standing && $0.act != .senko }
        for m in kids { m.cheerAt = clock + rng.r(0.15, 0.55) }
    }

    fileprivate func kidSenko(_ m: Snowman, _ dt: Float) {
        m.senkoT += dt
        m.squash.target = 0.8
        m.armB.target = 0.25
        m.facing.target = m.side * 0.25
        let hand = m.kidHand(-m.side)
        let ball = hand + V2(0, 8 * m.S)
        world.fireworks.kidSenko(hand: hand, ball: ball, t: m.senkoT, dt: dt)
        for o in men where o.watching != nil { o.watching = ball }
        if m.senkoT > 15.5 {
            m.act = .idle; m.t = 0; m.timer = rng.r(1, 3); m.senkoT = -1; m.squash.target = 1
            for o in men where o.watching != nil { o.watching = nil; o.squash.target = 1; o.timer = rng.r(0.5, 2) }
        }
    }

    fileprivate func kidOverlay(_ m: Snowman, _ dt: Float) {
        let rest = m.side * 2.64
        guard m.standing else { m.fanAng += (rest - m.fanAng) * min(dt * 6, 1); return }
        let fw = world.fireworks
        var focus: V2?
        if m.act == .senko { focus = m.kidHand(-m.side) + V2(0, 8 * m.S) }
        else if let w = m.watching { focus = w }
        else if let h = fw.hand { focus = h.at }
        else if let r = fw.climbing { focus = r }
        else if let s = fw.senko, !s.gone { focus = s.ball }
        else if fw.clock - fw.lastBurst.t < 3.5 { focus = fw.lastBurst.p }
        if let f = focus, simd_distance(world.cursor, m.headCenter) > 190 || m.watching != nil {
            let d = f - m.headCenter
            let n = max(simd_length(d), 1)
            m.look += (V2(d.x / n, -d.y / n) - m.look) * min(dt * 6, 1)
            if m.act == .idle { m.facing.target = clampf(d.x / n, -1, 1) * 0.3 }
        }
        if m.watching != nil && m.act == .idle {
            m.squash.target = 0.88
            m.timer = max(m.timer, 1)
        }
        if m.cheerAt >= 0 && clock >= m.cheerAt {
            m.cheerAt = -1; m.cheerUntil = clock + 1.1
            m.squash.v -= 3.2; m.headDy.v += 20
        }
        let cheering = clock < m.cheerUntil && m.act != .senko && m.act != .walk
        if m.act == .idle && clock > m.fanNext && m.watching == nil {
            m.fanUntil = clock + rng.r(3, 6); m.fanNext = m.fanUntil + rng.r(6, 14)
        }
        let fanning = m.act == .idle && clock < m.fanUntil && m.watching == nil
        var fanT = rest
        if cheering {
            m.armF.target = 1.95; m.armB.target = 1.7; m.mouth = -1
            fanT = -m.side * 0.15 + sin(clock * 9) * 0.25
        } else if fanning {
            m.armF.target = 0.8
            fanT = -m.side * 0.42 + sin(clock * 14 + m.seed) * 0.32
        } else if m.act == .senko {
            fanT = m.side * 2.9
        }
        m.fanAng += (fanT - m.fanAng) * min(dt * 12, 1)
    }
}

// MARK: - Lions for the New Year

extension Cast {
    fileprivate func directLions(_ dt: Float) {
        // The 青 dangles from the pointer: the nearest lion goes for it.
        if let q = world.newYear.qing, !q.eaten, !men.contains(where: { $0.act == .qing || $0.act == .chew }) {
            if let m = men.filter({ $0.standing && $0.species == .lion && [.idle, .walk, .shake, .wave].contains($0.act) })
                .min(by: { abs($0.x - q.ball.x) < abs($1.x - q.ball.x) }), abs(m.x - q.ball.x) < 420 {
                m.act = .qing; m.t = 0; m.hopT = -1; m.lift = 0
            }
        }
        // The pointer rests just above a lion: it crouches and pounces.
        inviteCooldown -= dt
        let c = world.cursor
        let near = men.filter { $0.standing && $0.act == .idle && abs($0.x - c.x) < 150 && $0.y - c.y > 10 && $0.y - c.y < 140 }
        if !near.isEmpty && simd_length(world.cursorV) < 40 && !world.playMode { still += dt } else { still = 0 }
        if still > 1.0, inviteCooldown <= 0, let m = near.first {
            inviteCooldown = 6; still = 0
            m.act = .pounce; m.t = 0
            m.side = c.x >= m.x ? 1 : -1
        }
    }

    fileprivate func lionOverlay(_ m: Snowman, _ dt: Float) {
        let t = clock
        m.rear.step(dt)
        if m.act != .qing { m.rear.target = 0 }
        if m.act == .walk || m.act == .qing { if m.hopT >= 0 { m.gait += dt * 16 } } else { m.gait += (round(m.gait / .pi) * .pi - m.gait) * min(dt * 8, 1) }
        m.tailWag = sin(t * (m.act == .idle ? 4 : 9) + m.seed) * 0.6
        m.jaw = max(m.jaw - dt * 2.5, 0)
        guard m.standing else { m.jaw = 0.8; return }
        if m.act == .wave { m.act = .shake; m.t = 0 }
        if m.act == .idle {
            // Head bobs to a drum only the lion hears.
            m.headDy.target = sin(t * 6.2 + m.seed) * 1.3
            if t > m.nextChomp { m.nextChomp = t + rng.r(2.5, 6); m.jaw = 0.75 }
            if t > m.nextShake { m.nextShake = t + rng.r(7, 14); m.act = .shake; m.t = 0 }
        } else if m.act == .walk {
            m.headDy.target = 0
        }
    }

    fileprivate func lionShake(_ m: Snowman, _ dt: Float) {
        m.facing.target = sin(m.t * 13) * 0.75
        m.headDx.target = sin(m.t * 13) * 2.2
        m.headDy.target = 1.5
        m.blink = m.t < 0.15 ? 1 : m.blink
        if m.t > 1.3 { m.act = .idle; m.t = 0; m.timer = rng.r(1, 3); m.facing.target = m.side * 0.3; m.headDx.target = 0 }
    }

    fileprivate func lionPounce(_ m: Snowman, _ dt: Float) {
        let c = world.cursor
        if m.t < 0.7 {
            m.squash.target = 0.8
            m.facing.target = m.side * 0.85
            m.headDy.target = -2
            m.tailWag = sin(m.t * 30) * 0.9
            m.walkTo = c.x
            return
        }
        if m.hopT < 0 && m.t < 0.75 {
            let (lo, hi) = span(m)
            m.hopFrom = m.x
            m.hopTo = clampf(m.x + clampf(m.walkTo - m.x, -60, 60), lo, hi)
            m.hopT = 0; m.hopDur = 0.5; m.hopH = 16
        }
        if m.hopT >= 0 {
            m.hopT += dt
            let u = min(m.hopT / m.hopDur, 1)
            m.x = mixf(m.hopFrom, m.hopTo, smoothf(u))
            m.lift = 4 * m.hopH * u * (1 - u)
            m.squash.target = u < 0.5 ? 1.15 : 1
            m.jaw = u > 0.6 ? 1 : 0.4
            m.headDy.target = 3
            if u >= 1 {
                m.hopT = -1; m.lift = 0; m.squash.v -= 3
                m.act = .idle; m.t = 0; m.timer = rng.r(1, 2.5); m.headDy.target = 0
            }
        }
    }

    /// 采青: trot under the 青, rear up for it, and jump if it is still out of reach.
    fileprivate func lionQing(_ m: Snowman, _ dt: Float) {
        guard let q = world.newYear.qing, !q.eaten else {
            m.act = .idle; m.t = 0; m.headDy.target = 0; m.timer = 1; return
        }
        let (lo, hi) = span(m)
        let tx = clampf(q.ball.x, lo, hi)
        if abs(tx - m.x) > 5 && m.rear.x < 0.4 {
            m.walkTo = tx
            _ = walk(m, dt, hopLen: 8)
            m.rear.target = 0
            m.headDy.target = 0
            m.jaw = max(m.jaw, 0.3)
            return
        }
        if abs(tx - m.x) > 18 { m.rear.target = 0; return }
        m.side = q.ball.x >= m.x ? 1 : -1
        m.facing.target = m.side * 0.3
        let mouth = m.lionMouth
        let gap = (m.headCenter.y + m.headR * m.S * 0.45) - q.ball.y
        m.rear.target = clampf(gap / (15 * m.S), 0, 1.5)
        m.headDy.target = 0
        m.jaw = 0.8
        m.tailWag = sin(clock * 14) * 0.9
        if simd_distance(mouth, q.ball) < 13 * m.S {
            world.newYear.eatQing()
            m.act = .chew; m.t = 0
            m.squash.v -= 2
            return
        }
        // Out of reach: leap for it now and then.
        if m.hopT < 0 && gap > 23 * m.S && m.t > 0.9 && m.rear.x > 1.3 {
            m.t = 0.2
            m.hopFrom = m.x; m.hopTo = m.x; m.hopT = 0; m.hopDur = 0.55; m.hopH = min(gap * 0.7, 40)
        }
        if m.hopT >= 0 {
            m.hopT += dt
            let u = min(m.hopT / m.hopDur, 1)
            m.lift = 4 * m.hopH * u * (1 - u)
            if u >= 1 { m.hopT = -1; m.lift = 0; m.squash.v -= 2.5 }
        }
    }

    /// Chews the 青, spits the leaves out in a spray, rears up to unroll a scroll of good wishes, bows.
    fileprivate func lionChew(_ m: Snowman, _ dt: Float) {
        m.headDy.target = m.t < 2.2 ? 6 : 0
        if m.t < 2.0 { m.jaw = abs(sin(m.t * 11)) * 0.45 }
        m.rear.target = (m.t > 2.4 && m.t < 7.0) ? 1.5 : 0
        if m.t > 2.6 && m.t < 7.0 { m.jaw = 0.55; m.facing.target = m.side * 0.15 }
        if m.t >= 2.0 && m.t - dt < 2.0 {
            m.jaw = 1
            let mouth = m.lionMouth
            for _ in 0..<26 {
                world.scatter(mouth, v: V2(m.side * rng.r(60, 240), rng.r(-260, -80)), kind: 3, size: rng.r(3, 5.2), seed: -1)
            }
            sparkle(mouth + V2(0, -6), n: 4, warm: true)
            world.cast.cheerAll()
        }
        if m.t > 7.3 && m.t < 8.2 { m.headDy.target = -5; m.lean.target = m.side * 0.12 } else { m.lean.target = 0 }
        if m.t > 8.4 { m.act = .idle; m.t = 0; m.timer = rng.r(1, 2); m.headDy.target = 0 }
    }

    /// The scroll a lion unrolls after 采青.
    static var wishes: String { L("恭喜发财", "恭喜發財", "恭喜發財") }

    fileprivate func emitScroll(_ m: Snowman, front: inout [SpriteGPU], fade: Float) {
        guard m.act == .chew else { return }
        let t = m.t
        let unroll = smoothf((t - 2.9) / 0.6) * (1 - smoothf((t - 6.4) / 0.4))
        guard unroll > 0.01 else { return }
        let top = m.lionMouth + V2(0, 1)
        let len: Float = 54, w: Float = 16
        front.append(SpriteGPU(a: V4(top.x, top.y, w, fade), b: V4(SK.scroll.rawValue, 0, unroll, len), c: .zero))
        let textH: Float = len - 8
        world.gLabels.append(LabelDraw(spec: .calligraphy(Cast.wishes, size: 30, vertical: true),
                                       center: top + V2(0, 5 + textH * 0.5), height: textH,
                                       tint: V4(0.98, 0.8, 0.36, fade * min(unroll * 1.4, 1)), reveal: unroll))
    }

    func cheerAll() {
        for o in men where o.standing && o.act == .idle { o.squash.v -= 3; o.jaw = 1 }
    }
}


// MARK: - Jade rabbits

extension Cast {
    /// How far in front of a rabbit its pestle stands (matches drawRabbit).
    static func pestleReach(_ m: Snowman) -> Float { (m.bodyR * 0.45 + 4.2) * m.S }

    fileprivate func directRabbits(_ dt: Float) {
        let ma = world.midAutumn
        let rabbits = men.filter { $0.species == .rabbit }
        let free = rabbits.filter { $0.standing && [.idle, .walk].contains($0.act) }
        // The mortar and mallet stand on the Dock from the start.
        if ma.mortar == nil, let s = world.stage, !rabbits.isEmpty {
            let x = mixf(s.x0, s.x1, rng.chance(0.5) ? 0.36 : 0.64)
            ma.mortar = MidAutumn.Mortar(x: x, surf: s)
        }
        // A mooncake on the ground: the nearest free rabbit goes for it.
        for c in ma.cakes where c.surf != nil && c.bites < 4 && !rabbits.contains(where: { $0.cakeId == c.id }) {
            let cands = rabbits.filter { $0.standing && $0.surf === c.surf && $0.cakeId == nil && [.idle, .walk, .pound, .gaze].contains($0.act) }
            if let m = cands.min(by: { abs($0.x - c.p.x) < abs($1.x - c.p.x) }) {
                m.cakeId = c.id; m.act = .nibble; m.t = 0; m.hopT = -1; m.poundT = -1; m.prop = 0
            }
        }
        // The rabbit lantern: the two nearest follow it, one on each side, and sit up beneath it.
        if let l = ma.lantern {
            let gazing = rabbits.filter { $0.act == .gaze }
            if gazing.count < 2, let m = rabbits.filter({ $0.standing && [.idle, .walk, .pound].contains($0.act) })
                .min(by: { abs($0.x - l.ball.x) < abs($1.x - l.ball.x) }) {
                m.act = .gaze; m.t = 0; m.hopT = -1; m.poundT = -1; m.prop = 0
                m.gazeSlot = gazing.first.map { -$0.gazeSlot } ?? (m.x < l.ball.x ? -1 : 1)
            }
        }
        // Someone pounds mochi now and then.
        if clock > nextPound, clock > moonViewing, ma.lantern == nil, !rabbits.contains(where: { $0.act == .pound }) {
            nextPound = clock + rng.r(25, 45)
            if let mo = ma.mortar, let m = free.filter({ $0.surf === mo.surf }).min(by: { abs($0.x - mo.x) < abs($1.x - mo.x) }) {
                m.act = .pound; m.t = 0; m.hopT = -1; m.poundT = -1
            }
        }
        // 赏月: now and then they stop where they are, sit up and look at the moon together.
        if clock > nextMoonViewing, ma.lantern == nil, ma.rise >= 1 {
            nextMoonViewing = clock + rng.r(70, 120)
            moonViewing = clock + rng.r(9, 12)
            for m in free where m.act == .walk { m.walkTo = m.x }
        }
        // The pointer rests by a rabbit: it sits up and sniffs at it.
        inviteCooldown -= dt
        let c = world.cursor
        let near = free.filter { $0.act == .idle && simd_distance($0.headCenter, c) < 90 }
        if !near.isEmpty && simd_length(world.cursorV) < 40 && !world.playMode { still += dt } else { still = 0 }
        if still > 0.8, inviteCooldown <= 0, let m = near.first {
            inviteCooldown = 5; still = 0
            m.sniffUntil = clock + 2.6
            m.side = c.x >= m.x ? 1 : -1
        }
    }

    fileprivate func rabbitOverlay(_ m: Snowman, _ dt: Float) {
        m.earA.step(dt); m.earB.step(dt)
        if m.act == .wave {
            // A fast sweep nearby: thump, and dash off the other way.
            let (lo, hi) = span(m)
            let away: Float = m.x >= world.cursor.x ? 1 : -1
            m.walkTo = clampf(m.x + away * rng.r(70, 120), lo, hi)
            m.act = .walk; m.t = 0; m.hopT = -1
            m.squash.v -= 4; m.earA.v -= 20; m.earB.v += 20
        }
        if ![.pound, .nibble, .gaze].contains(m.act) { m.prop = 0 }
        if m.act != .pound { m.propAng = 0 }
        if m.act != .binky {
            var tilt: Float = 0, spread: Float = 0.2
            if m.lift > 0.5 { tilt = -m.side * 0.55 * min(m.lift / 5, 1); spread = 0.12 }
            if m.act == .gaze || clock < m.sniffUntil { spread = 0.08 }
            if m.act == .nibble { spread = 0.34; tilt = -m.side * 0.15 }
            m.earA.target = tilt + spread
            m.earB.target = tilt - spread
        }
        if m.standing && clock > m.nextTwitch {
            m.nextTwitch = clock + rng.r(1.4, 4.5)
            if rng.chance(0.5) { m.earA.v -= 16 } else { m.earB.v += 16 }
        }
        let sniffing = clock < m.sniffUntil || m.act == .nibble || m.act == .gaze
        m.nose = sniffing ? sin(clock * 30) * 0.5 : sin(clock * 2.6 + m.seed) * 0.12
        guard m.standing else { return }
        // Where the eyes go: the lantern, the pointer when it is close, now and then the moon.
        var focus: V2?
        if let l = world.midAutumn.lantern { focus = l.ball }
        else if clock < m.sniffUntil { focus = world.cursor }
        else if m.act == .idle, let moon = world.midAutumn.moon {
            if clock > m.moonUntil + 6 && rng.chance(dt * 0.12) { m.moonUntil = clock + rng.r(2.5, 4) }
            if clock < m.moonUntil || clock < moonViewing { focus = moon.p }
        }
        if let f = focus, m.act != .pound, m.act != .nibble {
            let d = f - m.headCenter
            let n = max(simd_length(d), 1)
            m.look += (V2(d.x / n, -d.y / n) - m.look) * min(dt * 6, 1)
            if m.act == .idle { m.facing.target = clampf(d.x / n, -1, 1) * 0.3 }
        }
        if m.act == .idle && clock < m.sniffUntil {
            m.prop = 1
            m.squash.target = 1.06
            m.facing.target = m.side * 0.4
        }
        // 赏月: sat up in profile toward the moon, head raised, ears together, as under the lantern.
        else if m.act == .idle && clock < moonViewing, let moon = world.midAutumn.moon, world.midAutumn.lantern == nil {
            m.side = moon.p.x >= m.x ? 1 : -1
            m.facing.target = m.side * 0.75
            m.prop = 1
            m.squash.target = 1.08
            m.headDy.target = 1
            m.earA.target = 0.08; m.earB.target = -0.08
        }
    }

    /// 玉兔捣药: hop to the mortar, take up the pestle, and pound in a steady beat.
    fileprivate func rabbitPound(_ m: Snowman, _ dt: Float) {
        guard let mo = world.midAutumn.mortar, mo.surf === m.surf, mo.surf.alive else { m.act = .idle; m.t = 0; m.timer = 2; return }
        let reach = Cast.pestleReach(m)
        let standSide: Float = m.x <= mo.x ? -1 : 1
        let (lo, hi) = span(m)
        var tx = mo.x + standSide * reach
        if tx < lo || tx > hi { tx = mo.x - standSide * reach }
        if m.poundT < 0 {
            if abs(tx - m.x) > 1.5 || m.hopT >= 0 {
                m.walkTo = tx
                _ = walk(m, dt, hopLen: 16)
                return
            }
            m.poundT = 0
            m.timer = rng.r(14, 20)
        }
        m.poundT += dt
        m.x += (tx - m.x) * min(dt * 6, 1)
        m.side = mo.x >= m.x ? 1 : -1
        m.facing.target = m.side * 0.45
        m.prop = 2
        m.look += (V2(m.side * 0.5, -0.6) - m.look) * min(dt * 6, 1)
        let start: Float = 0.4
        guard m.poundT > start else { m.propAng = 0; return }
        let period: Float = 0.9
        let q = m.poundT - start
        let ph = q.truncatingRemainder(dividingBy: period) / period
        let prev = max(q - dt, 0).truncatingRemainder(dividingBy: period) / period
        if ph < 0.42 { m.propAng = 1 - pow(1 - ph / 0.42, 2) }
        else if ph < 0.58 { m.propAng = 1 }
        else if ph < 0.7 { let u = (ph - 0.58) / 0.12; m.propAng = 1 - u * u }
        else { m.propAng = 0 }
        m.squash.target = ph < 0.58 ? 1 + 0.07 * m.propAng : (ph < 0.7 ? 1.02 : 0.95)
        m.headDy.target = ph < 0.58 ? 0.8 * m.propAng : -0.6
        m.lean.target = m.side * (ph >= 0.58 && ph < 0.8 ? 0.1 : 0.04)
        if prev < 0.7 && ph >= 0.7 {
            world.midAutumn.mortar?.squash = 1
            m.squash.v -= 1.4
            m.earA.v -= 7; m.earB.v += 7
        }
        if m.poundT > m.timer && ph > 0.9 {
            m.poundT = -1; m.prop = 0; m.propAng = 0
            m.walkTo = clampf(m.x - m.side * 34, lo, hi)
            m.act = .walk; m.t = 0
        }
    }

    /// A mooncake on the ground: hop over, sit up with it, nibble it away, then a binky.
    fileprivate func rabbitNibble(_ m: Snowman, _ dt: Float) {
        let ma = world.midAutumn
        guard let id = m.cakeId, let i = ma.cakes.firstIndex(where: { $0.id == id }), ma.cakes[i].held || ma.cakes[i].surf === m.surf, m.standing else {
            if let id = m.cakeId, let i = ma.cakes.firstIndex(where: { $0.id == id }), ma.cakes[i].held {
                ma.cakes[i].held = false; ma.cakes[i].surf = nil; ma.cakes[i].v = V2(0, -40)
            }
            m.cakeId = nil; m.act = .idle; m.t = 0; m.timer = 1; m.poundT = -1; return
        }
        let c = ma.cakes[i]
        let (lo, hi) = span(m)
        let sideOf: Float = m.x <= c.p.x ? -1 : 1
        var tx = c.p.x + sideOf * 10.5 * m.S
        if tx < lo || tx > hi { tx = c.p.x - sideOf * 10.5 * m.S }
        if m.poundT < 0 {
            if abs(tx - m.x) > 2 || m.hopT >= 0 {
                m.walkTo = tx
                _ = walk(m, dt, hopLen: 18)
                return
            }
            m.poundT = 0; m.timer = 1.2
            m.side = c.p.x >= m.x ? 1 : -1
        }
        m.poundT += dt
        m.facing.target = m.side * 0.3
        m.squash.target = 1.04
        // Picked up after a moment and held to the chest
        if m.poundT > 0.35 {
            m.prop = 1.25
            ma.cakes[i].held = true
            let hold = m.world(V2(m.side * m.bodyR * 0.45, m.bodyR * 0.75 * m.sy + 3.6))
            let k = min(dt * 12, 1)
            ma.cakes[i].p += (hold - ma.cakes[i].p) * k
            ma.cakes[i].rot = sin(m.poundT * 2.3) * 0.08
        } else {
            m.prop = 1
            m.headDy.target = -1.5
        }
        if m.poundT > 0.35 { m.headDy.target = -1.0 + sin(m.poundT * 20) * 0.4 }
        m.look += (V2(m.side * 0.3, -0.8) - m.look) * min(dt * 6, 1)
        m.timer -= dt
        if m.timer <= 0 && m.poundT > 0.6 {
            m.timer = 1.0
            ma.cakes[i].bites += 1
            sparkle(ma.cakes[i].p + V2(0, -6), n: 2, warm: true)
            if ma.cakes[i].bites >= 4 {
                m.cakeId = nil; m.poundT = -1; m.prop = 0
                m.act = .binky; m.t = 0
            }
        }
    }

    /// The rabbit lantern overhead: sit up tall beneath it, paws raised.
    fileprivate func rabbitGaze(_ m: Snowman, _ dt: Float) {
        guard let l = world.midAutumn.lantern else { m.act = .idle; m.t = 0; m.timer = 1.5; m.prop = 0; return }
        let (lo, hi) = span(m)
        let tx = clampf(l.ball.x + m.gazeSlot * 16 * m.S, lo, hi)
        if abs(tx - m.x) > 24 || m.hopT >= 0 {
            m.walkTo = tx
            m.rest = min(m.rest, 0.05)
            _ = walk(m, dt, hopLen: abs(tx - m.x) > 80 ? 30 : 20)
            m.prop = 0
            return
        }
        m.side = l.ball.x >= m.x ? 1 : -1
        m.facing.target = m.side * 0.3
        m.prop = 1
        m.squash.target = 1.08
        m.headDy.target = 1
    }

    /// The happy leap: straight up, a twist in the air, ears every which way.
    fileprivate func rabbitBinky(_ m: Snowman, _ dt: Float) {
        let dur: Float = 0.62
        let u = m.t / dur
        if u < 0.18 {
            m.squash.target = 0.8
        } else if u < 1 {
            let s = (u - 0.18) / 0.82
            m.lift = 4 * 15 * s * (1 - s)
            m.squash.target = s < 0.5 ? 1.14 : 1
            m.lean.target = sin(s * .pi) * 0.55 * m.side
            m.facing.target = -m.side * 0.7 * sin(s * .pi)
            m.earA.target = 1.1; m.earB.target = -0.4
            m.squint = 1
        } else {
            m.lift = 0
            m.squash.x = min(m.squash.x, 0.88); m.squash.v -= 2.5
            m.lean.target = 0
            m.act = .idle; m.t = 0; m.timer = rng.r(1.5, 3)
        }
    }
}


// MARK: - New Year's Eve

extension Cast {
    /// Snowmen watch the count, bob on every number, and cheer when the year turns.
    fileprivate func countdownOverlay(_ m: Snowman, _ dt: Float) {
        let cd = world.countdown
        guard m.standing else { return }
        // Watching the sky: nobody wanders off to make room
        m.watching = cd.focus
        if m.countBeat != cd.beat {
            m.countBeat = cd.beat
            m.squash.v -= 1.6
        }
        guard cd.cheer > 0, m.act == .idle || m.act == .wave else { m.cheerUntil = 0; return }
        m.timer = max(m.timer, 1)
        // Both arms up and out in a V, waving
        m.armF.target = 1.0 + sin(clock * 12 + m.seed) * 0.28 * cd.cheer
        m.armB.target = 1.05 + sin(clock * 12 + m.seed + 1.7) * 0.28 * cd.cheer
        m.mouth = 1
        // Little jumps, each to its own beat
        if m.cheerUntil <= 0 && clock > m.cheerAt && cd.cheer > 0.6 {
            m.cheerUntil = clock + 0.4
            m.squash.v -= 2.4
        }
        if m.cheerUntil > 0 {
            let u = 1 - (m.cheerUntil - clock) / 0.4
            if u >= 1 { m.cheerUntil = 0; m.lift = 0; m.squash.v -= 2.6; m.cheerAt = clock + rng.r(0.15, 0.55) }
            else { m.lift = 4 * 10 * u * (1 - u) + dt * 40 }
        }
    }
}

// MARK: - White-eyes

extension Cast {
    /// A place to land: a spot on the Dock or on top of a window, not taken by another bird.
    fileprivate func birdSpot(_ m: Snowman, preferNear x: Float? = nil) -> (V2, Surface)? {
        let wins = world.surfaces.filter { $0.kind == .window && $0.alive && $0.n > 90 }
        for _ in 0..<10 {
            let s: Surface? = (wins.isEmpty || rng.chance(0.55)) ? world.stage : wins.randomElement(using: &rng)
            guard let s, s.n > 50 else { continue }
            var px = s.x0 + rng.r(24, Float(s.n) - 24)
            if let x, s === world.stage, rng.chance(0.6) { px = clampf(x + rng.r(-160, 160), s.x0 + 24, s.x1 - 24) }
            guard let i = s.cell(px), s.vis[i] != 0 else { continue }
            if men.contains(where: { $0 !== m && $0.species == m.species && simd_distance($0.act == .fly ? $0.flyTo : V2($0.x, $0.y), V2(px, s.topAt(px))) < 26 }) { continue }
            return (V2(px, s.topAt(px) + 1.4), s)
        }
        return nil
    }

    fileprivate func birdFlyTo(_ m: Snowman, _ p: V2, surf: Surface?, perch: Bool = false) {
        m.flyFrom = V2(m.x, m.y)
        m.flyTo = p; m.flySurf = surf; m.perching = perch
        let d = simd_distance(m.flyFrom, p)
        m.flyDur = clampf(0.45 + d / 520, 0.5, 2.2)
        m.flyCtrl = (m.flyFrom + p) * 0.5 + V2(0, -min(30 + d * 0.28, 160))
        m.flyT = 0; m.act = .fly; m.t = 0
        m.surf = nil; m.lift = 0; m.hopT = -1; m.peckN = 0; m.peck = 0
        m.squash.v -= 2
    }

    fileprivate func birdTakeOff(_ m: Snowman, near x: Float? = nil) {
        if let (p, s) = birdSpot(m, preferNear: x) { birdFlyTo(m, p, surf: s) }
        else if let s = world.stage { let px = clampf(m.x, s.x0 + 24, s.x1 - 24); birdFlyTo(m, V2(px, s.topAt(px) + 1.4), surf: s) }
    }

    func startleBirds(at p: V2, within r: Float = 220) {
        for m in men where (m.species == .mejiro || m.species == .magpie) && (m.standing || m.act == .perch) && simd_distance(m.bodyCenter, p) < r {
            birdTakeOff(m)
        }
    }

    fileprivate func directBirds(_ dt: Float) {
        let birds = men.filter { $0.species == world.scene.species }
        // 七夕: the bridge is called; every magpie on the Dock flies up to take a place in it.
        if world.qixi.bridgeOn {
            for m in birds where (m.standing || (m.act == .fly && !m.perching)) && m.wake > 0.5 {
                if world.qixi.claim(m.id, near: V2(m.x, m.y)) != nil, let pp = perchTarget(m) { birdFlyTo(m, pp, surf: nil, perch: true) }
            }
        }
        // A sprig in hand: the nearest bird comes to perch on it.
        if world.scene.species == .mejiro, let pp = world.sakura.perch, !birds.contains(where: { $0.act == .perch || ($0.act == .fly && $0.perching) }) {
            if let m = birds.filter({ $0.standing && $0.wake > 0.5 }).min(by: { simd_distance(V2($0.x, $0.y), pp) < simd_distance(V2($1.x, $1.y), pp) }) {
                birdFlyTo(m, pp, surf: nil, perch: true)
            }
        }
        // Now and then one moves to another spot, often a window top.
        if clock > nextBuild {
            nextBuild = clock + rng.r(7, 16)
            if let m = birds.filter({ $0.standing && $0.act == .idle }).randomElement(using: &rng) { birdTakeOff(m) }
        }
    }

    /// Somewhere to perch in mid-air: the sprig in hand, or a place in the magpie bridge.
    fileprivate func perchTarget(_ m: Snowman) -> V2? {
        m.species == .magpie ? world.qixi.slot(of: m.id) : world.sakura.perch
    }

    fileprivate func birdFly(_ m: Snowman, _ dt: Float) {
        m.flyT += dt
        var to = m.flyTo
        if m.perching {
            guard let pp = perchTarget(m) else { m.perching = false; birdTakeOff(m); return }
            to = pp; m.flyTo = pp
        } else if let s = m.flySurf {
            if s.alive, let i = s.cell(to.x), s.vis[i] != 0 { to.y = s.topAt(to.x) + 1.4; m.flyTo = to }
            else if m.flyT > 0.1 { birdTakeOff(m); return }
        }
        let u = min(m.flyT / m.flyDur, 1)
        let e = u * u * (3 - 2 * u)
        let a = m.flyFrom, c = m.flyCtrl
        let pos = (1 - e) * (1 - e) * a + 2 * (1 - e) * e * c + e * e * to
        let dx = pos.x - m.x
        if abs(dx) > 0.15 { m.side = dx > 0 ? 1 : -1 }
        m.x = pos.x; m.y = pos.y
        m.flap += dt * (u > 0.86 ? 26 : 42)
        if m.species == .magpie { m.lean.target = m.perching ? world.qixi.angle(of: m.id) * smoothf(clampf((u - 0.72) / 0.28, 0, 1)) : 0 }
        m.tail += (0.3 - m.tail) * min(dt * 6, 1)
        guard u >= 1 else { return }
        m.flap = 0
        if m.perching { m.act = .perch; m.t = 0; m.squash.x = 0.86; m.squash.v -= 2; return }
        if let s = m.flySurf, s.alive, let i = s.cell(m.x), s.vis[i] != 0 {
            m.surf = s
            m.groundY = s.topAt(m.x) + 1.4; m.y = m.groundY
            m.act = .idle; m.t = 0; m.timer = rng.r(3, 7)
            m.squash.x = 0.84; m.squash.v -= 2; m.tail = -0.8
        } else { birdTakeOff(m) }
    }

    fileprivate func birdPerch(_ m: Snowman, _ dt: Float) {
        guard let pp = perchTarget(m) else { birdTakeOff(m, near: m.x); return }
        m.x = pp.x; m.y = pp.y
        if m.species == .magpie {
            // Wings held out, gliding in its place in the bridge
            m.side = world.qixi.side(of: m.id)
            m.lean.target = world.qixi.angle(of: m.id)
            m.flap = 0.55 + 0.22 * sin(clock * 2.2 + m.seed)
            return
        }
        if simd_length(world.cursorV) > 1100 && m.t > 0.6 { birdTakeOff(m, near: m.x); return }
        m.lean.target = clampf(-world.cursorV.x * 0.0005, -0.35, 0.35)
        m.side = 1
        if m.t > 0.4 && m.peckN == 0 && rng.chance(dt * 1.6) { m.peckN = Int(rng.r(2, 5)); m.peckT = 0 }
    }

    fileprivate func birdOverlay(_ m: Snowman, _ dt: Float) {
        m.homeTimer = 0
        if m.act != .fly && m.act != .carried && m.act != .air && !(m.act == .perch && m.species == .magpie) { m.flap = 0 }
        if m.act == .carried { m.flap += dt * 46 }
        // Thrown or dropped, or swept at: it flies.
        if m.act == .air || m.act == .wave || m.act == .dizzy || m.act == .offstage { birdTakeOff(m, near: m.x); return }
        if m.act == .walk, abs(m.walkTo - m.x) > 50 {
            if rng.chance(0.4) { birdTakeOff(m, near: m.x); return }
            m.walkTo = m.x + clampf(m.walkTo - m.x, -36, 36)
        }
        if m.act == .walk && m.hopT < 0 { m.rest = min(m.rest, 0.06) }
        m.tail += (-m.tail * 4 + sin(clock * 2 + m.seed) * 0.05) * min(dt, 0.05)
        // Pecking: quick dips in runs of two to five
        if m.peckN > 0 {
            m.peckT += dt
            let k = m.peckT / 0.3
            m.peck = k < 0.6 ? sin(min(k / 0.6, 1) * .pi) : 0
            if k >= 1 { m.peckT = 0; m.peckN -= 1 }
        } else { m.peck = max(m.peck - dt * 8, 0) }
        guard m.act == .idle else { return }
        if clock > m.nextLook {
            m.nextLook = clock + rng.r(0.6, 2.4)
            if rng.chance(0.45) { m.side = -m.side }
            m.headDy.v += rng.r(-20, 20)
            if m.peckN == 0 && rng.chance(0.45) { m.peckN = Int(rng.r(2, 5)); m.peckT = 0 }
        }
        // A little song, a beat at a time.
        if clock > m.nextSong {
            m.nextSong = clock + rng.r(9, 22)
            m.songUntil = clock + 0.9
        }
        if clock < m.songUntil {
            let k = (m.songUntil - clock) / 0.9
            m.beak = max(sin(k * 3 * .pi), 0)
            m.headDy.target = 0.6
        } else { m.beak = max(m.beak - dt * 8, 0); m.headDy.target = 0 }
    }
}


// MARK: - Tree frogs

extension Cast {

    fileprivate func directFrogs(_ dt: Float) {
        let frogs = men.filter { $0.species == .frog }
        // An umbrella overhead: the frogs come in out of the rain, side by side beneath it.
        if let c = world.rain.canopy {
            let under = frogs.filter { $0.standing && abs($0.x - c.x) < 420 && $0.y > c.y }
                .sorted { abs($0.x - c.x) < abs($1.x - c.x) }
            for (i, m) in under.enumerated() where m.act == .idle || m.act == .walk {
                let (lo, hi) = span(m)
                let slot = Float(i) - Float(under.count - 1) * 0.5
                let tx = clampf(c.x + slot * 22 * m.S, lo, hi)
                if abs(tx - m.x) > 8 { m.walkTo = tx; m.act = .walk; m.t = 0 }
                m.sheltering = true
            }
        } else {
            for m in frogs where m.sheltering { m.sheltering = false; m.timer = rng.r(1, 3) }
        }
        // The pointer rests just above a frog: out comes the tongue.
        inviteCooldown -= dt
        let c = world.cursor
        let near = frogs.filter { $0.standing && $0.act == .idle && $0.tongueT < 0 && simd_distance($0.headCenter, c) < 85 && c.y < $0.y }
        if !near.isEmpty && simd_length(world.cursorV) < 40 && !world.playMode { still += dt } else { still = 0 }
        for m in near {
            // Something small hovering just above: sit tight and stare at it.
            m.timer = max(m.timer, 1.5)
            let d = c - m.headCenter
            let n = max(simd_length(d), 1)
            m.look += (V2(d.x / n, -d.y / n) - m.look) * min(dt * 8, 1)
            m.facing.target = clampf(d.x / n, -1, 1) * 0.4
        }
        if still > 0.9, inviteCooldown <= 0, let m = near.first {
            inviteCooldown = 4; still = 0
            m.tongueTgt = c; m.tongueT = 0
        }
    }

    /// A shower comes on: every frog calls within a couple of seconds.
    func frogChorus() {
        for m in men where m.species == .frog && m.croakN == 0 { m.nextCroak = clock + rng.r(0.6, 2.8) }
    }

    fileprivate func frogOverlay(_ m: Snowman, _ dt: Float) {
        if m.act == .wave { m.act = .idle; m.squash.v -= 3; m.croakN = 1; m.croakT = 0 }
        // Frogs sit and wait: a long rest after every move.
        if m.act == .idle && m.t <= dt && !m.sheltering { m.timer = rng.r(5, 12) }
        // Throat: a slow pulse at rest, ballooning when it calls
        if m.croakN > 0 {
            m.croakT += dt
            let k = m.croakT / 0.42
            m.croak = k < 0.45 ? smoothf(k / 0.45) : (k < 0.65 ? 1 : max(1 - (k - 0.65) / 0.35, 0))
            if k >= 1 { m.croakT = 0; m.croakN -= 1 }
        } else {
            m.croak = 0.06 + 0.05 * sin(clock * 3.1 + m.seed)
            if m.act == .idle && clock > m.nextCroak && m.tongueT < 0 {
                m.nextCroak = clock + rng.r(9, 20)
                m.croakN = Int(rng.r(2, 4))
                m.croakT = 0
            }
        }
        // Tongue: out, a beat, back in
        if m.tongueT >= 0 {
            m.tongueT += dt
            let u = m.tongueT
            m.tongue = u < 0.08 ? u / 0.08 : (u < 0.14 ? 1 : max(1 - (u - 0.14) / 0.12, 0))
            if u >= 0.08 && u - dt < 0.08 {
                if world.rain.eatFirefly(near: m.tongueTgt, within: 14) { m.squint = 1; m.squash.v -= 2 }
            }
            if u > 0.3 { m.tongueT = -1; m.tongue = 0 }
        }
        guard m.standing else { return }
        // Watch the nearest firefly, and snap at one that comes close.
        if let f = world.rain.nearestFly(m.headCenter) {
            let d = f - m.headCenter
            let n = max(simd_length(d), 1)
            if n < 260 {
                m.look += (V2(d.x / n, -d.y / n) - m.look) * min(dt * 6, 1)
                if m.act == .idle { m.facing.target = clampf(d.x / n, -1, 1) * 0.4 }
                if n < 60 * m.S && d.y < 0 && m.tongueT < 0 && m.act == .idle && rng.chance(dt * 3) {
                    m.tongueTgt = f; m.tongueT = 0
                }
            }
        }
        if m.sheltering && m.act == .idle {
            m.timer = max(m.timer, 1)
            m.squint = max(m.squint, 0.5)
            if let c = world.rain.canopy { m.look += (V2(0, 1) - m.look) * min(dt * 3, 1); _ = c }
        }
    }
}


// MARK: - Squirrels

extension Cast {
    fileprivate func directSquirrels(_ dt: Float) {
        let au = world.autumn
        let sq = men.filter { $0.species == .squirrel }
        let free = sq.filter { $0.standing && [.idle, .walk].contains($0.act) && $0.acornId == nil }
        // An acorn on the ground: the nearest squirrel races for it; the others stop and flick.
        for a in au.acorns where a.surf != nil && !a.held && !a.buried && !sq.contains(where: { $0.acornId == a.id }) {
            let cands = sq.filter { $0.standing && $0.surf === a.surf && $0.acornId == nil && [.idle, .walk, .forage].contains($0.act) }
            if let m = cands.min(by: { abs($0.x - a.p.x) < abs($1.x - a.p.x) }) {
                m.acornId = a.id; m.act = .nibble; m.t = 0; m.hopT = -1; m.poundT = -1; m.caching = false; m.prop = 0
                for o in sq where o !== m { o.flickV += 10 * o.side }
            }
        }
        // Leaves raked into a heap: somebody dives in.
        if clock > nextDive {
            nextDive = clock + 0.5
            if let (s, x) = au.raked(), let m = free.filter({ $0.surf === s && abs($0.x - x) < 500 }).min(by: { abs($0.x - x) < abs($1.x - x) }) {
                nextDive = clock + rng.r(7, 11)
                m.digX = x; m.act = .dive; m.t = 0; m.hopT = -1; m.poundT = -1; m.timer = -1
                au.heap = nil
            }
        }
        // Foraging in the leaves now and then
        if clock > nextForage {
            nextForage = clock + rng.r(7, 14)
            if let m = free.filter({ $0.act == .idle }).randomElement(using: &rng), let x = leafySpot(m) {
                m.digX = x; m.act = .forage; m.t = 0; m.hopT = -1; m.poundT = -1
            }
        }
        // The rake coming close: out of its way.
        if let r = au.rake {
            for m in sq where m.standing && abs(m.x - r.p.x) < 46 && abs(m.groundY - r.p.y) < 50
                && ([.idle, .forage].contains(m.act) || (m.act == .walk && m.t > 0.8)) {
                sqFlee(m, from: r.p.x)
            }
        }
        // The pointer resting close by: sit up tall and stare at it.
        let c = world.cursor
        let near = free.filter { $0.act == .idle && simd_distance($0.headCenter, c) < 110 }
        if !near.isEmpty && simd_length(world.cursorV) < 40 && !world.playMode { still += dt } else { still = 0 }
        if still > 0.5 { for m in near { m.timer = max(m.timer, 1); m.sniffUntil = clock + 0.4 } }
    }

    fileprivate func squirrelOverlay(_ m: Snowman, _ dt: Float) {
        if m.act == .wave { sqFlee(m, from: world.cursor.x) }
        var upT: Float = 1
        switch m.act {
        case .walk: upT = (m.hopT < 0 && m.rest > 0.25) ? 1 : 0
        case .forage, .cache: upT = m.poundT >= 0 ? 0.15 : 0
        case .dive: upT = m.timer > 0 ? 1 : 0
        case .nibble: upT = m.poundT >= 0.3 ? (m.caching ? 0.2 : 1) : 0
        case .air, .carried: upT = 0.3
        default: upT = 1
        }
        m.up.target = upT
        m.up.step(dt)
        // Drawn out through a bound, bunched on landing
        if m.hopT >= 0 {
            let u = m.hopT / m.hopDur
            m.stretch = u < 0.2 ? -0.35 * u / 0.2 : (u < 0.84 ? sin((u - 0.2) / 0.64 * .pi) : -0.3)
        } else if m.act != .dive { m.stretch += -m.stretch * min(dt * 10, 1) }
        // The tail: a damped spring, flicked now and then
        m.flickV += (-m.flick * 110 - m.flickV * 7) * dt
        m.flick += m.flickV * dt
        if m.standing && clock > m.nextFlick {
            m.nextFlick = clock + (m.act == .idle ? rng.r(1.5, 5) : rng.r(3, 7))
            m.flickV += rng.r(6, 11) * rng.sign()
        }
        m.cheek += ((m.caching && m.acornId != nil ? 1 : 0) - m.cheek) * min(dt * 8, 1)
        // Glances in jerks, not sweeps
        if m.act == .idle && m.standing {
            if clock > m.nextJerk {
                m.nextJerk = clock + rng.r(0.35, 1.4)
                m.lookSnap = V2(rng.r(-1, 1), rng.r(-0.3, 0.8))
                if rng.chance(0.25) { m.side = -m.side; m.squash.v -= 1.2 }
                m.headDy.v += rng.r(-14, 14)
            }
            if clock < m.sniffUntil {
                let d = world.cursor - m.headCenter
                let n = max(simd_length(d), 1)
                m.lookSnap = V2(d.x / n, -d.y / n)
                m.side = d.x >= 0 ? 1 : -1
                m.squash.target = 1.07
            }
            m.look = m.lookSnap
        }
        m.facing.target = m.side * 0.6
    }

    fileprivate func sqFlee(_ m: Snowman, from x: Float) {
        sqDropAcorn(m)
        let (lo, hi) = span(m)
        let away: Float = m.x >= x ? 1 : -1
        m.walkTo = clampf(m.x + away * rng.r(90, 150), lo, hi)
        m.act = .walk; m.t = 0; m.hopT = -1; m.rest = 0; m.poundT = -1; m.prop = 0
        m.flickV += 14 * rng.sign(); m.squash.v -= 3
    }

    fileprivate func sqDropAcorn(_ m: Snowman) {
        let au = world.autumn
        if let id = m.acornId, let i = au.acorns.firstIndex(where: { $0.id == id }), au.acorns[i].held {
            au.acorns[i].held = false; au.acorns[i].surf = nil; au.acorns[i].v = V2(m.side * 20, -60)
        }
        m.acornId = nil; m.caching = false
    }

    /// Somewhere along the ledge with leaves to dig in.
    fileprivate func leafySpot(_ m: Snowman) -> Float? {
        guard let s = m.surf else { return nil }
        let (lo, hi) = span(m)
        guard hi > lo else { return nil }
        var best: (Float, Float)?
        for _ in 0..<14 {
            let x = clampf(m.x + rng.r(-260, 260), lo, hi)
            guard abs(x - m.x) > 20, let i = s.cell(x), s.vis[i] != 0, s.h[i] > 0.9 else { continue }
            if best == nil || s.h[i] > best!.1 { best = (x, s.h[i]) }
        }
        return best?.0
    }

    /// Paws going in the leaves: they fly out behind.
    fileprivate func kickLeaves(_ m: Snowman, at x: Float, _ dt: Float) {
        guard let s = m.surf, let i = s.cell(x), s.vis[i] != 0 else { return }
        if s.h[i] > 0.3 {
            for dx in -3...3 { if let j = s.cell(x + Float(dx)) { s.h[j] = max(s.h[j] - dt * 0.8, 0) } }
            if rng.chance(dt * 9) {
                world.scatter(V2(x, s.topAt(x) - 1), v: V2(-m.side * rng.r(40, 110), -rng.r(70, 160)), kind: 5, size: rng.r(8, 12))
            }
        }
    }

    /// An acorn: bound over, pick it up, then sit and eat it, or carry it off to bury.
    fileprivate func sqEat(_ m: Snowman, _ dt: Float) {
        let au = world.autumn
        guard let id = m.acornId, let i = au.acorns.firstIndex(where: { $0.id == id }), m.standing,
              au.acorns[i].held || (au.acorns[i].surf === m.surf && !au.acorns[i].buried) else {
            sqDropAcorn(m); m.act = .idle; m.t = 0; m.timer = 1; m.poundT = -1; m.prop = 0; return
        }
        let a = au.acorns[i]
        if m.poundT < 0 {
            let reach = 1.05 * m.bodyR * m.S
            let sideOf: Float = m.x <= a.p.x ? -1 : 1
            let (lo, hi) = span(m)
            var tx = a.p.x + sideOf * reach
            if tx < lo || tx > hi { tx = a.p.x - sideOf * reach }
            if abs(tx - m.x) > 2 || m.hopT >= 0 {
                m.walkTo = tx; m.rest = min(m.rest, 0.02)
                _ = walk(m, dt, hopLen: 24)
                return
            }
            m.poundT = 0
            m.side = a.p.x >= m.x ? 1 : -1
            m.caching = rng.chance(0.45) && leafySpot(m) != nil
            m.timer = m.caching ? 0.55 : rng.r(4, 6)
        }
        m.poundT += dt
        if m.poundT < 0.3 { m.prop = 0; m.headDy.target = -2; return }
        au.acorns[i].held = true
        m.headDy.target = 0
        let hold = m.caching ? m.sqMouth : m.sqPaws
        au.acorns[i].p += (hold - au.acorns[i].p) * min(dt * 16, 1)
        au.acorns[i].rot = m.caching ? 1.4 * m.side : -0.35 * m.side + sin(m.poundT * 3) * 0.1
        if m.caching {
            m.prop = 0
            if m.poundT > m.timer {
                if let x = leafySpot(m) { m.digX = x; m.act = .cache; m.t = 0; m.poundT = -1 } else { m.caching = false; m.timer = m.poundT + 4 }
            }
            return
        }
        m.prop = 1
        m.nib += dt * 4.5
        m.headDy.target = sin(m.nib * 6.2832 * 2) * 0.35
        m.look = V2(m.side * 0.4, -0.6)
        if m.poundT > m.timer {
            au.acorns[i].eaten = true
            m.acornId = nil; m.poundT = -1; m.prop = 0
            m.flickV += 9 * m.side
            m.act = .idle; m.t = 0; m.timer = rng.r(1, 2.5)
        }
    }

    /// Carry it in the cheeks to a drift of leaves, dig, put it in, pat it over.
    fileprivate func sqCache(_ m: Snowman, _ dt: Float) {
        let au = world.autumn
        guard m.standing else { sqDropAcorn(m); m.act = .idle; m.poundT = -1; m.prop = 0; return }
        let i = m.acornId.flatMap { id in au.acorns.firstIndex { $0.id == id } }
        if m.poundT < 0 {
            guard let i else { m.act = .idle; m.t = 0; m.timer = 1; m.caching = false; return }
            au.acorns[i].p = m.sqMouth
            if abs(m.digX - m.x) > 2 || m.hopT >= 0 {
                m.walkTo = m.digX; m.rest = min(m.rest, 0.3)
                _ = walk(m, dt, hopLen: 24)
                return
            }
            m.poundT = 0
        }
        m.poundT += dt
        let digX = m.x + m.side * 1.05 * m.bodyR * m.S
        if m.poundT < 1.3 {
            m.prop = 2; m.nib += dt * 5
            if let i { au.acorns[i].p = m.sqMouth }
            kickLeaves(m, at: digX, dt)
        } else if m.poundT < 1.6 {
            m.prop = 0; m.headDy.target = -3
            if let i { au.acorns[i].p += (V2(digX, m.groundY - 2) - au.acorns[i].p) * min(dt * 14, 1) }
        } else if m.poundT < 2.6 {
            if let i, !au.acorns[i].buried {
                au.acorns[i].buried = true; au.acorns[i].held = false
                au.acorns[i].p = V2(digX, m.groundY); au.acorns[i].surf = m.surf
                m.acornId = nil; m.caching = false
            }
            m.prop = 2; m.nib += dt * 3; m.headDy.target = -1
            if let s = m.surf, rng.chance(dt * 6) { s.deposit(digX, area: 0.6, width: 6) }
        } else {
            m.prop = 0; m.poundT = -1; m.headDy.target = 0
            m.flickV += 8 * m.side
            m.act = .idle; m.t = 0; m.timer = rng.r(1, 3)
        }
    }

    /// Digging about in the leaves; a buried acorn close by gets found and eaten.
    fileprivate func sqForage(_ m: Snowman, _ dt: Float) {
        guard m.standing else { m.act = .idle; m.poundT = -1; m.prop = 0; return }
        if m.poundT < 0 {
            if abs(m.digX - m.x) > 2 || m.hopT >= 0 { m.walkTo = m.digX; _ = walk(m, dt, hopLen: 24); return }
            m.poundT = 0; m.timer = rng.r(1.6, 3)
        }
        m.poundT += dt
        let digX = m.x + m.side * 1.05 * m.bodyR * m.S
        m.prop = 2; m.nib += dt * 5
        kickLeaves(m, at: digX, dt)
        guard m.poundT > m.timer else { return }
        m.poundT = -1; m.prop = 0
        let au = world.autumn
        if let j = au.acorns.firstIndex(where: { $0.buried && $0.surf === m.surf && abs($0.p.x - digX) < 40 }) {
            au.acorns[j].buried = false; au.acorns[j].v = .zero; au.acorns[j].p = V2(digX, m.groundY - 3.2)
            m.acornId = au.acorns[j].id; m.act = .nibble; m.t = 0
            return
        }
        m.act = .idle; m.t = 0; m.timer = rng.r(1, 3)
    }

    /// A heap of leaves: get a run at it, wiggle, and leap in. Leaves everywhere.
    fileprivate func sqDive(_ m: Snowman, _ dt: Float) {
        guard m.standing, let s = m.surf else { m.act = .idle; m.poundT = -1; return }
        let x = m.digX
        if m.poundT < 0 {
            let from: Float = m.x <= x ? -1 : 1
            let (lo, hi) = span(m)
            var tx = x + from * 64
            if tx < lo || tx > hi { tx = x - from * 64 }
            if abs(tx - m.x) > 3 || m.hopT >= 0 {
                m.walkTo = tx; m.rest = min(m.rest, 0.05)
                _ = walk(m, dt, hopLen: 24)
                return
            }
            m.poundT = 0; m.side = x >= m.x ? 1 : -1; m.hopFrom = m.x; m.timer = -1
        }
        m.poundT += dt
        let t = m.poundT
        if t < 0.55 {
            m.squash.target = 0.8
            m.flickV += sin(t * 40) * 1.5
            m.stretch = -0.3
        } else if t < 1.1 {
            let u = (t - 0.55) / 0.55
            m.x = mixf(m.hopFrom, x, u)
            m.lift = 4 * 24 * u * (1 - u)
            m.stretch = sin(u * .pi) * 1.1
            m.squash.target = 1.08
        } else if m.timer < 0 {
            m.timer = 1
            m.x = x; m.lift = 0; m.stretch = 0
            var taken: Float = 0
            for dx in -16...16 {
                if let i = s.cell(x + Float(dx)), s.vis[i] != 0 { let k = s.h[i] * 0.7; s.h[i] -= k; taken += k }
            }
            let top = s.topAt(x)
            for _ in 0..<min(Int(taken * 0.8) + 14, 60) {
                world.scatter(V2(x + rng.r(-10, 10), top - rng.r(2, 8)), v: V2(rng.r(-170, 170), -rng.r(140, 340)), kind: 5, size: rng.r(9, 15))
            }
            m.squash.x = 0.7; m.squash.v -= 4; m.squint = 1
            m.flickV += 16 * m.side
        } else if t > 2.8 {
            m.poundT = -1; m.timer = rng.r(1, 2)
            m.act = .idle; m.t = 0
        } else {
            m.squint = max(m.squint, 0.8)
        }
    }
}
