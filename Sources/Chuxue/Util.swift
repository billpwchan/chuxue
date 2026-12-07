import Foundation
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

/// The one source of randomness for everything on screen, so a film with a fixed seed comes out the same every time.
struct RNG: RandomNumberGenerator {
    private var s: UInt64
    init(seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000) | 1) { s = seed }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func f() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * f() }
    mutating func i(_ n: Int) -> Int { Int(next() % UInt64(max(n, 1))) }
    mutating func chance(_ p: Float) -> Bool { f() < p }
    mutating func sign() -> Float { f() < 0.5 ? -1 : 1 }
}

nonisolated(unsafe) var rng = RNG()

@inline(__always) func clampf(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
@inline(__always) func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func smoothf(_ t: Float) -> Float { let x = clampf(t, 0, 1); return x * x * (3 - 2 * x) }
@inline(__always) func hashf(_ n: Float) -> Float { let s = sin(n * 127.1 + 311.7) * 43758.5453; return s - floor(s) }

func noise1(_ x: Float) -> Float {
    let i = floor(x), f = x - i, u = f * f * (3 - 2 * f)
    return mixf(hashf(i), hashf(i + 1), u) * 2 - 1
}

struct Spring {
    var x: Float
    var v: Float = 0
    var target: Float
    var k: Float
    var d: Float
    init(_ x: Float, k: Float, d: Float) { self.x = x; self.target = x; self.k = k; self.d = d }
    mutating func step(_ dt: Float) {
        let n = dt > 1.0 / 90 ? 2 : 1
        let h = dt / Float(n)
        for _ in 0..<n {
            v += ((target - x) * k - v * d) * h
            x += v * h
        }
    }
}

struct GlobalGeometry {
    static var primaryHeight: CGFloat = 1080
}

/// UI language: the one picked in the panel, else the bundle's best match when running as the app,
/// else the system's first choice.
enum Lang: String {
    case hans, hant, en

    /// Set from Settings.language; nil follows the system.
    static var chosen: Lang?
    static var current: Lang { chosen ?? system }

    static let system: Lang = {
        let bundled = Bundle.main.localizations.contains("zh-Hans")
        let id = (bundled ? Bundle.main.preferredLocalizations.first : Locale.preferredLanguages.first) ?? "en"
        if id.hasPrefix("zh-Hant") || id.hasPrefix("zh-HK") || id.hasPrefix("zh-TW") || id.hasPrefix("zh-MO") { return .hant }
        if id.hasPrefix("zh") { return .hans }
        return .en
    }()
}

func L(_ hans: String, _ hant: String, _ en: String) -> String {
    switch Lang.current {
    case .hans: return hans
    case .hant: return hant
    case .en: return en
    }
}
