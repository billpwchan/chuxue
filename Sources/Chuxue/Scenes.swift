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

/// What each scene offers the hand, in the words the panel and the desktop hints use.
struct SceneGuide {
    /// `press` and `stroke` are mouse gestures made while ⌥ is held, like `click`.
    enum Gesture { case hold, click, press, stroke, drag, rest, calendar }
    struct Tip { let gesture: Gesture; let text: String }

    /// When the calendar brings the scene on its own.
    let when: String
    /// Hold ⌥: what appears at the pointer. Nil when holding alone does nothing visible.
    let hold: String?
    /// ⌥-click.
    let click: String
    let more: [Tip]
    /// The residents' name for their on/off switch.
    let residents: String

    var tips: [Tip] {
        (hold.map { [Tip(gesture: .hold, text: $0)] } ?? []) + [Tip(gesture: .click, text: click)] + more
    }
}

extension SceneID {
    /// The card label: the full name unless it would not fit under a thumbnail.
    var cardName: String { self == .fireworks ? L("花火大会", "花火大會", "Fireworks") : name }

    var guide: SceneGuide {
        switch self {
        case .snow:
            return SceneGuide(when: L("冬天 · 12 月至 3 月中", "冬天 · 12 月至 3 月中", "Winter · December to mid-March"),
                              hold: nil,
                              click: L("扔一个雪球", "扔一個雪球", "Throw a snowball"),
                              more: [.init(gesture: .drag, text: L("拎起雪人，甩出去", "拎起雪人，甩出去", "Pick up a snowman and fling it")),
                                     .init(gesture: .rest, text: L("指针在雪人旁停一会儿，它会回敬你", "指標在雪人旁停一會兒，它會回敬你", "Linger by a snowman and it throws one back"))],
                              residents: L("雪人", "雪人", "Snowmen"))
        case .countdown:
            return SceneGuide(when: L("12 月 31 日 · 午夜自动倒数", "12 月 31 日 · 午夜自動倒數", "December 31 · counts down at midnight"),
                              hold: nil,
                              click: L("倒数时放一发烟花，平时扔雪球", "倒數時放一發煙花，平時扔雪球", "Launch a shell during the show, a snowball otherwise"),
                              more: [.init(gesture: .drag, text: L("拎起雪人，甩出去", "拎起雪人，甩出去", "Pick up a snowman and fling it"))],
                              residents: L("雪人", "雪人", "Snowmen"))
        case .lunarNewYear:
            return SceneGuide(when: L("除夕至正月十五", "除夕至正月十五", "Lunar New Year’s Eve to the Lantern Festival"),
                              hold: L("吊一棵青，引醒狮来采", "吊一棵青，引醒獅來採", "Dangle the greens for the lion to catch"),
                              click: L("点一串鞭炮", "點一串鞭炮", "Set off firecrackers"),
                              more: [], residents: L("醒狮", "醒獅", "Lions"))
        case .sakura:
            return SceneGuide(when: L("3 月中至 4 月", "3 月中至 4 月", "Mid-March to April"),
                              hold: L("举一枝樱花，绣眼鸟会飞来停", "舉一枝櫻花，繡眼鳥會飛來停", "Hold out a sprig and a white-eye perches"),
                              click: L("撒一把花瓣", "撒一把花瓣", "Toss a handful of petals"),
                              more: [.init(gesture: .stroke, text: L("刮起一阵花吹雪", "颳起一陣花吹雪", "Whip up a flurry of petals"))],
                              residents: L("绣眼鸟", "繡眼鳥", "White-eyes"))
        case .rain:
            return SceneGuide(when: L("5 月至 7 月下旬", "5 月至 7 月下旬", "May to late July"),
                              hold: L("撑一把伞，青蛙会来躲雨", "撐一把傘，青蛙會來躲雨", "Open an umbrella and the frogs shelter"),
                              click: L("放出几只萤火虫", "放出幾隻螢火蟲", "Let out a few fireflies"),
                              more: [.init(gesture: .rest, text: L("指针在青蛙旁停一会儿，它会伸舌头", "指標在青蛙旁停一會兒，牠會伸舌頭", "Linger by a frog and out comes its tongue"))],
                              residents: L("青蛙", "青蛙", "Frogs"))
        case .qixi:
            return SceneGuide(when: L("农历七月初七前后", "農曆七月初七前後", "Around the 7th of the 7th lunar month"),
                              hold: L("唤喜鹊搭桥，牛郎织女相会", "喚喜鵲搭橋，牛郎織女相會", "Call the magpies to bridge the Milky Way"),
                              click: L("在竹枝上挂一张愿望签", "在竹枝上掛一張願望籤", "Hang a wish on the bamboo"),
                              more: [], residents: L("喜鹊", "喜鵲", "Magpies"))
        case .fireworks:
            return SceneGuide(when: L("7 月下旬至 8 月", "7 月下旬至 8 月", "Late July to August"),
                              hold: L("点一根线香花火，手稳住别晃", "點一根線香花火，手穩住別晃", "Light a sparkler and keep it steady"),
                              click: L("放一发烟花", "放一發煙花", "Launch a shell"),
                              more: [
                                  .init(gesture: .press, text: L("蓄力，蓄满是一发尺玉", "蓄力，蓄滿是一發尺玉", "Charge it; a full charge is the big one")),
                                  .init(gesture: .stroke, text: L("在天上画个形状，烟花照着开", "在天上畫個形狀，煙花照著開", "Draw a shape; the shell opens in it")),
                              ],
                              residents: L("浴衣小孩", "浴衣小孩", "Kids in yukata"))
        case .midAutumn:
            return SceneGuide(when: L("农历八月十五前后", "農曆八月十五前後", "Around the 15th of the 8th lunar month"),
                              hold: L("提一盏兔子灯", "提一盞兔子燈", "Carry a rabbit lantern"),
                              click: L("丢一块月饼，玉兔会来啃", "丟一塊月餅，玉兔會來啃", "Drop a mooncake for the rabbits"),
                              more: [], residents: L("玉兔", "玉兔", "Moon rabbits"))
        case .autumn:
            return SceneGuide(when: L("9 月至 11 月", "9 月至 11 月", "September to November"),
                              hold: L("拿耙子把落叶扫成堆", "拿耙子把落葉掃成堆", "Rake the leaves into a heap"),
                              click: L("丢几颗橡果", "丟幾顆橡果", "Drop a few acorns"),
                              more: [.init(gesture: .rest, text: L("扫成一堆，松鼠会钻进去", "掃成一堆，松鼠會鑽進去", "Squirrels dive into the heaps"))],
                              residents: L("松鼠", "松鼠", "Squirrels"))
        }
    }
}

extension SceneID.Fall {
    /// The amount slider's name and its end icons; nil when nothing falls.
    var amount: (name: String, low: String, high: String)? {
        switch self {
        case .snow: return (L("雪量", "雪量", "Snowfall"), "snowflake", "cloud.snow.fill")
        case .rain: return (L("雨量", "雨量", "Rainfall"), "cloud.drizzle", "cloud.heavyrain.fill")
        case .petals: return (L("落花", "落花", "Petals"), "camera.macro", "camera.macro")
        case .leaves: return (L("落叶", "落葉", "Leaves"), "leaf", "leaf.fill")
        case .osmanthus: return (L("桂花", "桂花", "Osmanthus"), "sparkle", "sparkles")
        case .none: return nil
        }
    }

    /// The window-heap switch, for what heaps up.
    var pileName: String {
        switch self {
        case .petals: return L("窗口落花", "視窗落花", "Petals on windows")
        case .leaves: return L("窗口落叶", "視窗落葉", "Leaves on windows")
        default: return L("窗口积雪", "視窗積雪", "Snow on windows")
        }
    }

    var shakeName: String {
        switch self {
        case .petals: return L("抖落花瓣", "抖落花瓣", "Shake off the petals")
        case .leaves: return L("抖落落叶", "抖落落葉", "Shake off the leaves")
        default: return L("抖落积雪", "抖落積雪", "Shake off the snow")
        }
    }
}
