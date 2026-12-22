import Foundation
import ServiceManagement

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var snowing: Bool { didSet { d.set(snowing, forKey: "snowing") } }
    @Published var amount: Double { didSet { d.set(amount, forKey: "amount") } }
    @Published var wind: Double { didSet { d.set(wind, forKey: "wind") } }
    @Published var windowSnow: Bool { didSet { d.set(windowSnow, forKey: "windowSnow") } }
    @Published var snowmen: Bool { didSet { d.set(snowmen, forKey: "snowmen") } }
    @Published var lights: Bool { didSet { d.set(lights, forKey: "lights") } }
    @Published var music: Bool { didSet { d.set(music, forKey: "music") } }
    @Published var volume: Double { didSet { d.set(volume, forKey: "volume") } }
    @Published var track: Int { didSet { d.set(track, forKey: "track") } }
    /// "auto" follows the calendar; otherwise a SceneID raw value.
    @Published var sceneMode: String { didSet { d.set(sceneMode, forKey: "sceneMode") } }
    @Published var sound: Bool { didSet { d.set(sound, forKey: "sound") } }
    /// "system", or a Lang raw value.
    @Published var language: String {
        didSet { d.set(language, forKey: "language"); Lang.chosen = Lang(rawValue: language) }
    }

    private init() {
        d.register(defaults: [
            "snowing": true, "amount": 0.45, "wind": 0.12, "windowSnow": true,
            "snowmen": true, "lights": true, "music": false, "volume": 0.55, "track": 0,
            "sceneMode": "auto", "sound": false, "language": "system",
        ])
        snowing = d.bool(forKey: "snowing")
        amount = d.double(forKey: "amount")
        wind = d.double(forKey: "wind")
        windowSnow = d.bool(forKey: "windowSnow")
        snowmen = d.bool(forKey: "snowmen")
        lights = d.bool(forKey: "lights")
        music = d.bool(forKey: "music")
        volume = d.double(forKey: "volume")
        track = d.integer(forKey: "track")
        sceneMode = d.string(forKey: "sceneMode") ?? "auto"
        sound = d.bool(forKey: "sound")
        language = d.string(forKey: "language") ?? "system"
        Lang.chosen = Lang(rawValue: language)
    }

    /// The scene chosen, or the calendar's, if it is open today; First Snow otherwise. A trial wins while it lasts.
    var targetScene: SceneID {
        let store = Store.shared
        if let t = store.trial, t.until > Store.clock() { return t.scene }
        let want = chosenScene
        return store.isOpen(want) ? want : .snow
    }

    /// A card in the panel picks its scene and starts it; today's card goes back to following the calendar, so a
    /// look at New Year's Eve and back to the snow doesn't leave the desktop snowing through midnight.
    /// A scene outside the Collection one owns plays for a while instead, on the real desktop.
    func pick(_ id: SceneID) {
        let store = Store.shared, today = SceneID.forDate(Store.clock())
        if !snowing { snowing = true }
        if store.isOpen(id) {
            store.endTrial()
            sceneMode = id == today ? "auto" : id.rawValue
        } else if !store.isTrying(id) {
            store.startTrial(id)
        }
    }

    var chosenScene: SceneID {
        sceneMode == "auto" ? SceneID.forDate(Store.clock()) : (SceneID(rawValue: sceneMode) ?? .snow)
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
            objectWillChange.send()
        }
    }

    var amountName: String {
        switch amount {
        case ..<0.2: return L("小雪", "小雪", "Light snow")
        case ..<0.5: return L("中雪", "中雪", "Snow")
        case ..<0.8: return L("大雪", "大雪", "Heavy snow")
        default: return L("暴雪", "暴雪", "Blizzard")
        }
    }

    var windName: String {
        let w = abs(wind)
        if w < 0.06 { return L("无风", "無風", "Still air") }
        let arrow = wind < 0 ? "←" : "→"
        switch w {
        case ..<0.35: return L("微风", "微風", "Breeze") + " \(arrow)"
        case ..<0.7: return L("风", "風", "Wind") + " \(arrow)"
        default: return L("大风", "大風", "Gale") + " \(arrow)"
        }
    }
}
