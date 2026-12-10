import AppKit
import CryptoKit

/// The Collection: every scene on any day. First Snow is always free, and so is each festival
/// through its own days, so everyone's desktop changes on the same evening.
///
/// A key is checked offline against the public half of the signing key (scripts/license/mint.swift);
/// nothing is sent anywhere. The source is open, so this is an honour system that keeps paying simple.
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var owned = false
    /// A locked scene playing for a short while, so it can be seen on one's own desktop first.
    @Published private(set) var trial: (scene: SceneID, until: Date)?
    static let trialLength: TimeInterval = 90

    /// Trials run on this clock; a film runs them on its own.
    static var clock: () -> Date = { Date() }

    private static let publicKey = "SCv1RnHRxlASuSCu/HWQVljjYSMFX8OTh1EMqMetXgk="
    private let d = UserDefaults.standard
    private var trialTimer: Timer?

    private init() {
        if let k = d.string(forKey: "collectionKey"), Store.valid(k) { owned = true }
        if let s = ProcessInfo.processInfo.environment["CHUXUE_OWNED"] { owned = s == "1" }
    }

    /// Mainland China buys on 闲鱼 through a page served from Tokyo (GitHub is unreliable there);
    /// everyone else through the card checkout linked from the README.
    static var inChina: Bool { Locale.current.region?.identifier == "CN" || Lang.current == .hans }

    static var checkout: URL {
        if inChina { return URL(string: "https://chuxue.billpwchan.art/#buy")! }
        let zh = "https://github.com/billpwchan/chuxue/blob/main/README.zh-CN.md"
        var c = URLComponents(string: L(zh, zh, "https://github.com/billpwchan/chuxue"))!
        c.fragment = L("免费和收藏版", "免费和收藏版", "free-and-the-collection")
        return c.url!
    }

    static var price: String { inChina ? "¥1.99" : L("US$6.99", "US$6.99", "$6.99") }

    func isOpen(_ id: SceneID, on date: Date = Store.clock()) -> Bool { owned || id.isFree(on: date) }

    func isTrying(_ id: SceneID) -> Bool { trial.map { $0.scene == id && $0.until > Store.clock() } ?? false }

    func startTrial(_ id: SceneID) {
        trial = (id, Store.clock().addingTimeInterval(Store.trialLength))
        trialTimer?.invalidate()
        trialTimer = Timer.scheduledTimer(withTimeInterval: Store.trialLength, repeats: false) { [weak self] _ in
            self?.trial = nil
        }
    }

    func endTrial() {
        trialTimer?.invalidate()
        trial = nil
    }

    /// Accepts a bare key, or any text with one in it (a receipt, a chuxue://redeem/ link).
    @discardableResult
    func redeem(_ text: String) -> Bool {
        guard let k = Store.findKey(in: text) else { return false }
        d.set(k, forKey: "collectionKey")
        owned = true
        endTrial()
        return true
    }

    /// Finds a signed key or a short code anywhere in the text; a short code comes back normalised.
    static func findKey(in text: String) -> String? {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        for m in longKey.matches(in: text, range: all) {
            let k = ns.substring(with: m.range)
            if validLong(k) { return k }
        }
        let flat = flatten(text) as NSString
        for m in shortCode.matches(in: flat as String, range: NSRange(location: 0, length: flat.length)) {
            let c = normalize(flat.substring(with: m.range))
            if validCode(c) { return c }
        }
        return nil
    }

    /// A code typed with a Chinese input method: full-width letters, digits and spaces, and dashes like ——.
    private static func flatten(_ s: String) -> String {
        var t = s.precomposedStringWithCompatibilityMapping
        for d in ["‐", "‑", "‒", "–", "—", "―", "−"] { t = t.replacingOccurrences(of: d, with: "-") }
        return t
    }

    private static let longKey = try! NSRegularExpression(pattern: "CX-[A-Za-z0-9_-]{90,100}")
    private static let shortCode = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9])[A-Za-z0-9]{4}(?:[- ]{0,2}[A-Za-z0-9]{4}){3}(?![A-Za-z0-9])")

    private static func valid(_ key: String) -> Bool { validLong(key) || validCode(normalize(key)) }

    // Short codes: 16 characters of Crockford base32 (80 bits), easy to read off a phone and type.
    // Only a 12-byte hash of each ships (Resources/codes.bin, from scripts/license/codes.swift),
    // so a code can't be read out of the app, only bought.
    private static let codeHashes: Set<Data> = {
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/codes.bin").standardized
        guard let d = try? Data(contentsOf: Bundle.main.url(forResource: "codes", withExtension: "bin") ?? dev) else { return [] }
        return Set(stride(from: 0, to: d.count - 11, by: 12).map { d.subdata(in: $0..<$0 + 12) })
    }()

    /// Upper case without separators; O reads as 0, I and L as 1, as Crockford base32 allows.
    private static func normalize(_ s: String) -> String {
        String(s.uppercased().compactMap { c -> Character? in
            switch c {
            case "-", " ": return nil
            case "O": return "0"
            case "I", "L": return "1"
            default: return c
            }
        })
    }

    private static func validCode(_ c: String) -> Bool {
        guard c.count == 16 else { return false }
        return codeHashes.contains(Data(SHA256.hash(data: Data(("chuxue/code/" + c).utf8)).prefix(12)))
    }

    private static func validLong(_ key: String) -> Bool {
        guard key.hasPrefix("CX-"),
              let raw = Data(base64URL: String(key.dropFirst(3))), raw.count == 72,
              let pkData = Data(base64Encoded: publicKey),
              let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: pkData) else { return false }
        let serial = raw.prefix(8), sig = raw.dropFirst(8)
        return pk.isValidSignature(sig, for: Data("chuxue/collection/".utf8) + serial)
    }
}

extension SceneID {
    /// Free to everyone: First Snow, and each festival through its own days.
    func isFree(on date: Date) -> Bool {
        switch self {
        case .snow: return true
        case .countdown, .lunarNewYear, .qixi, .midAutumn: return SceneID.forDate(date) == self
        default: return false
        }
    }
}

private extension Data {
    init?(base64URL s: String) {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        self.init(base64Encoded: b)
    }
}
