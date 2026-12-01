import Foundation

/// The scenes, in calendar order from the first snow.
enum SceneID: String, CaseIterable, Identifiable {
    case snow, countdown, lunarNewYear, sakura, rain, qixi, fireworks, midAutumn, autumn

    var id: String { rawValue }

    var name: String {
        switch self {
        case .snow: return L("初雪", "初雪", "First Snow")
        case .countdown: return L("跨年", "跨年", "New Year’s Eve")
        case .lunarNewYear: return L("新春", "新春", "Lunar New Year")
        case .sakura: return L("花吹雪", "花吹雪", "Cherry Blossom")
        case .rain: return L("梅雨", "梅雨", "Rainy Season")
        case .qixi: return L("七夕", "七夕", "Qixi")
        case .fireworks: return L("花火大会", "花火大會", "Fireworks Festival")
        case .midAutumn: return L("中秋", "中秋", "Mid-Autumn")
        case .autumn: return L("红叶", "紅葉", "Autumn Leaves")
        }
    }

    /// What falls from the sky and settles, if anything.
    var fall: Fall {
        switch self {
        case .snow, .countdown: return .snow
        case .sakura: return .petals
        case .autumn: return .leaves
        case .rain: return .rain
        case .midAutumn: return .osmanthus
        case .lunarNewYear, .qixi, .fireworks: return .none
        }
    }

    enum Fall {
        case none, snow, petals, leaves, osmanthus, rain
        /// Whether what falls heaps up on the Dock and the windows.
        var piles: Bool { self == .snow || self == .petals || self == .leaves }
        /// How many fall, relative to snow, in the far, middle and near layers.
        var density: (Float, Float, Float) {
            switch self {
            case .snow: return (1, 1, 1)
            case .petals: return (0.3, 0.28, 0.3)
            case .leaves: return (0.14, 0.1, 0.12)
            case .osmanthus: return (0.14, 0.12, 0)
            case .rain: return (0.55, 0.6, 0.5)
            case .none: return (0, 0, 0)
            }
        }
    }

    /// What the heaps on the Dock and window tops are made of (the pile shader's material).
    var pileMaterial: Float {
        switch self {
        case .lunarNewYear: return 1
        case .sakura: return 2
        case .autumn: return 3
        default: return 0
        }
    }

    var hasSnowmen: Bool { self == .snow || self == .countdown }
    var hasLights: Bool { self == .snow || self == .countdown }

    /// The scene the calendar asks for on a given day (northern hemisphere seasons;
    /// lunar festivals from the Chinese calendar, so they move with it every year).
    static func forDate(_ date: Date, calendar greg: Calendar = Calendar(identifier: .gregorian)) -> SceneID {
        let c = greg.dateComponents([.month, .day], from: date)
        let m = c.month ?? 1, d = c.day ?? 1
        if (m == 12 && d == 31) || (m == 1 && d == 1) { return .countdown }

        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = greg.timeZone
        let l = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        if l.isLeapMonth != true, let lm = l.month, let ld = l.day {
            if lm == 1 && ld <= 15 { return .lunarNewYear }
            if lm == 7 && (5...7).contains(ld) { return .qixi }
            if lm == 8 && (12...17).contains(ld) { return .midAutumn }
        }
        // 除夕, the last day of the twelfth month, opens the new year.
        if let tomorrow = greg.date(byAdding: .day, value: 1, to: date) {
            let t = lunar.dateComponents([.month, .day, .isLeapMonth], from: tomorrow)
            if t.month == 1 && t.day == 1 && t.isLeapMonth != true { return .lunarNewYear }
        }
        switch (m, d) {
        case (3, 15...), (4, _): return .sakura
        case (5, _), (6, _), (7, ...20): return .rain
        case (7, _), (8, _): return .fireworks
        case (9, _), (10, _), (11, _): return .autumn
        default: return .snow
        }
    }

    /// The Lantern Festival nights: the 13th to the 15th of the first lunar month.
    static func isLanternFestival(_ date: Date) -> Bool {
        let l = Calendar(identifier: .chinese).dateComponents([.month, .day, .isLeapMonth], from: date)
        return l.month == 1 && (l.day ?? 0) >= 13 && l.isLeapMonth != true
    }

    /// Halloween dresses the autumn scene for its last week of October.
    static func isHalloween(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: date)
        return c.month == 10 && (c.day ?? 0) >= 25
    }
}
