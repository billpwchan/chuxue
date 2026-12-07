import Foundation

/// A gust on top of the breeze: for a few seconds it swells, sends a river of the scene's petals or
/// leaves across the screen and tears some loose from the heaps. 花吹雪 in spring, 木枯らし in autumn.
final class Gust {
    unowned let world: World
    private let kind: UInt8
    private let size: ClosedRange<Float>, nearSize: ClosedRange<Float>
    private let rate: Float
    private var clock: Float = 0
    private var next: Float = 12
    private var t: Float = -1
    private var amp: Float = 0
    private var debt: Float = 0

    init(world: World, kind: UInt8, size: ClosedRange<Float>, nearSize: ClosedRange<Float>, rate: Float) {
        self.world = world; self.kind = kind; self.size = size; self.nearSize = nearSize; self.rate = rate
    }

    /// The first comes a few seconds after the scene does.
    func reset() { t = -1; world.gust = 0; next = clock + 12 }

    func update(_ dt: Float, active: Bool) {
        clock += dt
        // Only its own gust is stopped: the other scene's may be blowing.
        guard active else { if t >= 0 { t = -1; world.gust = 0 }; return }
        if t < 0 && clock > next {
            t = 0
            amp = rng.r(150, 230) * rng.sign()
            next = clock + rng.r(24, 42)
        }
        guard t >= 0 else { return }
        t += dt
        let u = t / 5
        world.gust = amp * sin(min(u, 1) * .pi)
        if u < 0.75 { flurry(dt, swell: sin(min(u / 0.75, 1) * .pi)) }
        if u >= 1 { t = -1; world.gust = 0 }
    }

    private func flurry(_ dt: Float, swell: Float) {
        let x = amp > 0 ? world.minX - 20 : world.maxX + 20
        debt += dt * rate * swell
        while debt >= 1 {
            debt -= 1
            let near = rng.chance(0.08)
            world.scatter(V2(x, rng.r(world.minY, world.maxY - 60)), v: V2(amp * rng.r(1.2, 2.0) * (near ? 1.5 : 1), rng.r(-40, 20)),
                          kind: kind, size: near ? rng.r(nearSize.lowerBound, nearSize.upperBound) : rng.r(size.lowerBound, size.upperBound), near: near)
        }
        for s in world.surfaces where s.alive {
            guard s.n > 4, rng.chance(dt * 9 * swell) else { continue }
            let x = s.x0 + rng.r(0, Float(s.n))
            guard let i = s.cell(x), s.vis[i] != 0, s.h[i] > 0.6 else { continue }
            s.h[i] = max(s.h[i] - 0.8, 0)
            for _ in 0..<2 {
                world.scatter(V2(x + rng.r(-4, 4), s.topAt(x) - 2), v: V2(amp * rng.r(0.6, 1.1), rng.r(-90, -30)), kind: kind,
                              size: rng.r(size.lowerBound, size.upperBound))
            }
        }
    }
}
