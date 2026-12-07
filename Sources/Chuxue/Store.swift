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

    /// Where the Collection is bought: Alipay and WeChat through 爱发电 for Simplified Chinese, a card checkout elsewhere.
    static var checkout: URL {
        URL(string: L("https://github.com/billpwchan/chuxue/blob/main/README.zh-CN.md#免费和收藏版",
                      "https://github.com/billpwchan/chuxue/blob/main/README.zh-CN.md#免费和收藏版",
                      "https://github.com/billpwchan/chuxue#free-and-the-collection")
            .addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)!)!
    }

    static var price: String { L("¥38", "US$6.99", "$6.99") }

    func isOpen(_ id: SceneID, on date: Date = Date()) -> Bool { owned || id.isFree(on: date) }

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

    static func findKey(in text: String) -> String? {
        let pattern = try! NSRegularExpression(pattern: "CX-[A-Za-z0-9_-]{90,100}")
        let ns = text as NSString
        for m in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let k = ns.substring(with: m.range)
            if valid(k) { return k }
        }
        return nil
    }

    private static func valid(_ key: String) -> Bool {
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
