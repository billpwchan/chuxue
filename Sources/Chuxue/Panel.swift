import SwiftUI
import AppKit

struct PanelActions {
    let shake: () -> Void
    let countdown: () -> Void
    let nextTrack: () -> Void
    let openAccessibility: () -> Void
    let quit: () -> Void

    static let none = PanelActions(shake: {}, countdown: {}, nextTrack: {}, openAccessibility: {}, quit: {})
}

struct PanelView: View {
    @ObservedObject var s = Settings.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var box = CollectionBoxState.shared
    @ObservedObject private var hover = Hover.shared
    let actions: PanelActions

    private var today: SceneID { SceneID.forDate(Date()) }
    private var scene: SceneID { s.targetScene }
    private var following: Bool { s.sceneMode == "auto" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 16)
            scenes
            Rule()
            Group {
                play
                adjust
            }
            .disabled(!s.snowing)
            .opacity(s.snowing ? 1 : 0.45)
            if scene.hasCarols {
                Rule()
                MusicRow(s: s, next: actions.nextTrack)
            }
            footer
        }
        .padding(.horizontal, 16)
        .padding(.top, 15)
        .padding(.bottom, 13)
        .frame(width: 336)
        .animation(.easeInOut(duration: 0.2), value: s.sceneMode)
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(L("初雪", "初雪", "Chuxue"))
                .font(.system(size: 17, weight: .semibold))
                .tracking(1)
            if !s.snowing {
                Text(L("已暂停", "已暫停", "Paused"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("⌃⌥⌘S")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .help(L("在任何地方按 ⌃⌥⌘S 暂停或继续", "在任何地方按 ⌃⌥⌘S 暫停或繼續", "Press ⌃⌥⌘S anywhere to pause or resume"))
            Toggle("", isOn: $s.snowing)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }

    private var scenes: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("场景", "場景", "Scenes"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(L("跟随日历", "跟隨日曆", "Follow the calendar"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Toggle("", isOn: Binding(get: { following }, set: { on in s.sceneMode = on ? "auto" : scene.rawValue }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
                    .help(L("每天按日期自动换场景", "每天按日期自動換場景", "Change scenes with the date"))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                ForEach(SceneID.allCases) { id in
                    SceneCard(id: id, selected: id == scene, today: id == today, hover: hover.card == id,
                              locked: !store.isOpen(id), trialEnds: store.isTrying(id) ? store.trial?.until : nil) { pick(id) }
                        .onHover { inside in
                            if inside { hover.card = id } else if hover.card == id { hover.card = nil }
                        }
                }
            }
            if !store.owned || box.thanks {
                CollectionBox(store: store, ui: box)
                    .padding(.top, 4)
                    .transition(.opacity)
            }
        }
    }

    private var play: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(scene.name)
                .font(.system(size: 14, weight: .semibold))
            Text(scene.guide.when)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(scene.guide.tips.enumerated()), id: \.offset) { _, tip in TipRow(tip: tip) }
            }
            .padding(.top, 11)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var adjust: some View {
        let fall = scene.fall
        VStack(alignment: .leading, spacing: 0) {
            if let a = fall.amount {
                IconSlider(value: $s.amount, range: 0...1, low: a.low, high: a.high, help: a.name, bigger: a.low == a.high)
                IconSlider(value: $s.wind, range: -1...1, low: "arrow.left", high: "arrow.right", help: L("风向和风力", "風向和風力", "Wind"), centerMark: true)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
            }
            VStack(spacing: 8) {
                ToggleRow(title: scene.guide.residents, isOn: $s.snowmen)
                if fall.piles { ToggleRow(title: fall.pileName, isOn: $s.windowSnow) }
                if scene.hasLights { ToggleRow(title: L("彩灯", "彩燈", "String lights"), isOn: $s.lights) }
                if scene == .fireworks || scene == .countdown {
                    ToggleRow(title: L("烟花声", "煙花聲", "Firework sounds"), isOn: $s.sound)
                }
            }
            if scene == .countdown {
                PanelButton(title: L("再倒数一次", "再倒數一次", "Count down again"), symbol: "timer", action: actions.countdown)
                    .padding(.top, 12)
            } else if fall.piles {
                PanelButton(title: fall.shakeName, symbol: "wind", action: actions.shake)
                    .padding(.top, 12)
            }
        }
        .padding(.top, 16)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !s.axTrusted {
                Button(action: actions.openAccessibility) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "dock.rectangle")
                        Text(L("允许「辅助功能」读取 Dock 的准确宽度", "允許「輔助使用」讀取 Dock 的準確寬度", "Allow Accessibility to read the Dock’s exact width"))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 14)
            }
            HStack {
                Toggle(L("登录时打开", "登入時開啟", "Open at login"), isOn: Binding(get: { s.launchAtLogin }, set: { s.launchAtLogin = $0 }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                LanguageMenu(s: s)
                Button(L("退出", "結束", "Quit"), action: actions.quit)
                    .padding(.leading, 12)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 14)
        }
    }

    /// A card picks its scene and starts it; today's card while following the calendar changes nothing.
    /// A scene outside the Collection one owns plays for a while instead, on the real desktop.
    private func pick(_ id: SceneID) {
        if !s.snowing { s.snowing = true }
        if store.isOpen(id) {
            store.endTrial()
            if !(following && id == today) { s.sceneMode = id.rawValue }
        } else if !store.isTrying(id) {
            store.startTrial(id)
        }
    }
}

/// The UI language, each named in itself; the first follows the system.
private struct LanguageMenu: View {
    @ObservedObject var s: Settings

    private static let choices: [(id: String, name: String)] = [("hans", "简体中文"), ("hant", "繁體中文"), ("en", "English")]

    private var title: String {
        Self.choices.first { $0.id == s.language }?.name ?? L("跟随系统", "跟隨系統", "System language")
    }

    var body: some View {
        Menu {
            Button { s.language = "system" } label: {
                if s.language == "system" { Image(systemName: "checkmark") }
                Text(L("跟随系统", "跟隨系統", "System language"))
            }
            Divider()
            ForEach(Self.choices, id: \.id) { c in
                Button { s.language = c.id } label: {
                    if s.language == c.id { Image(systemName: "checkmark") }
                    Text(c.name)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "globe").font(.system(size: 11))
                Text(title).font(.system(size: 12))
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
        .help(L("界面语言", "介面語言", "Language"))
    }
}

// MARK: Scene cards

/// Which card the pointer is over. Kept outside the views: @State needs a macro plugin
/// that the Command Line Tools do not ship.
final class Hover: ObservableObject {
    static let shared = Hover()
    @Published var card: SceneID?
}

enum SceneThumbs {
    private static var cache: [SceneID: NSImage] = [:]

    static func image(_ id: SceneID) -> NSImage? {
        if let i = cache[id] { return i }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/scenes/\(id.rawValue).jpg").standardized
        guard let url = Bundle.main.url(forResource: id.rawValue, withExtension: "jpg", subdirectory: "scenes")
                ?? (FileManager.default.fileExists(atPath: dev.path) ? dev : nil),
              let img = NSImage(contentsOf: url) else { return nil }
        cache[id] = img
        return img
    }
}

private struct SceneCard: View {
    let id: SceneID
    let selected: Bool
    let today: Bool
    let hover: Bool
    let locked: Bool
    let trialEnds: Date?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                thumb
                    .padding(3)
                    .overlay { ring }
                Text(id.cardName)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(id.guide.when)
        .accessibilityLabel(id.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var thumb: some View {
        Color.black
            .aspectRatio(16 / 10, contentMode: .fit)
            .overlay {
                if let img = SceneThumbs.image(id) {
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
            .overlay(alignment: .topLeading) {
                if today {
                    Text(L("今天", "今天", "Today"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .padding(4)
                }
            }
            .overlay(alignment: .bottom) {
                if locked && hover && !selected {
                    Text(L("试看", "試看", "Try"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .padding(.bottom, 4)
                        .transition(.opacity)
                }
            }
            .brightness(hover && !selected ? 0.07 : 0)
            .scaleEffect(hover && !selected ? 1.02 : 1)
            .animation(.easeOut(duration: 0.15), value: hover)
    }

    /// The selection ring; on a trial it runs down with the time left.
    @ViewBuilder private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        if let end = trialEnds {
            TimelineView(.animation(minimumInterval: 0.25)) { ctx in
                let left = max(end.timeIntervalSince(ctx.date) / Store.trialLength, 0)
                shape.inset(by: 1).trim(from: 0, to: left)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(180))
            }
        } else {
            shape.strokeBorder(Color.accentColor, lineWidth: 2).opacity(selected ? 1 : 0)
        }
    }
}

final class CollectionBoxState: ObservableObject {
    static let shared = CollectionBoxState()
    @Published var entering = false
    @Published var code = ""
    @Published var wrong = false
    @Published var thanks = false

    func thank() {
        entering = false; code = ""
        withAnimation(.easeInOut(duration: 0.25)) { thanks = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { withAnimation(.easeInOut(duration: 0.4)) { self.thanks = false } }
    }
}

/// One quiet box for those who don't own the Collection yet: what's free, what it costs, and a way in for a key.
private struct CollectionBox: View {
    @ObservedObject var store: Store
    @ObservedObject var ui: CollectionBoxState
    @FocusState private var focused: Bool
    private var thanks: Bool { ui.thanks }
    private var entering: Bool { ui.entering }
    private var wrong: Bool { ui.wrong }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                if entering && !thanks {
                    TextField(L("按 ⌘V 粘贴兑换码", "按 ⌘V 貼上兌換碼", "Paste your key with ⌘V"), text: $ui.code)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .focused($focused)
                        .onSubmit(submit)
                        .onChange(of: ui.code) { _, text in
                            if store.redeem(text) { ui.thank() }
                        }
                        .onAppear { focused = true }
                } else {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(wrong ? Color.red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            if !thanks {
                VStack(alignment: .trailing, spacing: 3) {
                    Button { NSWorkspace.shared.open(Store.checkout) } label: {
                        Text(Store.price)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    .help(L("买下收藏版", "買下收藏版", "Buy the Collection"))
                    Button(entering ? L("取消", "取消", "Cancel") : L("兑换码", "兌換碼", "Redeem")) { toggleEntry() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.055)))
    }

    private var title: String {
        if thanks { return L("全部节令都是你的了", "全部節令都是你的了", "Every scene is yours") }
        if let t = store.trial { return L("正在试看「\(t.scene.name)」", "正在試看「\(t.scene.name)」", "Trying \(t.scene.name)") }
        return L("收藏版：四季节令，随时可看", "收藏版：四季節令，隨時可看", "Every scene, any day")
    }

    private var subtitle: String {
        if thanks { return L("谢谢你。以后的新场景也都在里面。", "謝謝你。以後的新場景也都在裡面。", "Thank you. New scenes will be in it too.") }
        if wrong { return L("这个兑换码不对，再看看？", "這個兌換碼不對，再看看？", "That key doesn’t look right.") }
        if store.trial != nil { return L("一分半后回到初雪。喜欢就收下。", "一分半後回到初雪。喜歡就收下。", "Back to First Snow in a minute and a half.") }
        return L("初雪和节日当天免费，点场景可以试看。", "初雪和節日當天免費，點場景可以試看。", "First Snow and festival days are free. Click a scene to try it.")
    }

    private func toggleEntry() {
        if entering { ui.entering = false; ui.code = ""; return }
        // A key already copied from the receipt is used at once, where reading the pasteboard raises no
        // system alert; otherwise the field takes a ⌘V, which macOS always allows.
        if Self.mayReadPasteboard, let s = NSPasteboard.general.string(forType: .string), store.redeem(s) { ui.thank(); return }
        // Typing needs the app active; a menu-bar app isn't, until asked.
        NSApp.activate()
        ui.entering = true
    }

    private static var mayReadPasteboard: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior == .alwaysAllow }
        return true
    }

    private func submit() {
        if store.redeem(ui.code) {
            ui.thank()
        } else {
            ui.entering = false; ui.code = ""; ui.wrong = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.ui.wrong = false }
        }
    }
}

// MARK: Rows

private struct Rule: View {
    var body: some View { Color.clear.frame(height: 18) }
}

private struct TipRow: View {
    let tip: SceneGuide.Tip

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark.frame(width: 62, alignment: .leading)
            Text(tip.text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var mark: some View {
        switch tip.gesture {
        case .hold: KeyMark(word: L("按住", "按住", "hold"))
        case .click: KeyMark(word: L("点一下", "點一下", "click"))
        case .drag: SymbolMark(symbol: "hand.draw", word: L("拖动", "拖動", "drag"))
        case .rest: SymbolMark(symbol: "cursorarrow", word: L("停留", "停留", "linger"))
        case .calendar: SymbolMark(symbol: "calendar", word: L("日期", "日期", "date"))
        }
    }
}

struct KeyCap: View {
    var key = "⌥"
    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .medium))
            .frame(minWidth: 19, minHeight: 17)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: 0.5))
    }
}

private struct KeyMark: View {
    let word: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            KeyCap()
            Text(word).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

private struct SymbolMark: View {
    let symbol: String
    let word: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 19)
            Text(word).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

private struct PanelButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
    }
}

private struct IconSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let low: String
    let high: String
    let help: String
    var centerMark = false
    /// The same symbol at both ends: the high end is drawn larger instead.
    var bigger = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: low)
                .font(.system(size: bigger ? 9 : 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Slider(value: $value, in: range)
                .controlSize(.small)
                .overlay(alignment: .center) {
                    if centerMark {
                        Capsule().fill(.secondary.opacity(0.5)).frame(width: 1.5, height: 9)
                            .allowsHitTesting(false)
                            .offset(y: 7)
                    }
                }
                .help(help)
            Image(systemName: high)
                .font(.system(size: bigger ? 13 : 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 16)
        }
    }
}

private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.mini)
        }
    }
}

private struct MusicRow: View {
    @ObservedObject var s: Settings
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { s.music.toggle() } label: {
                    Image(systemName: s.music ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(.primary.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(s.music ? L("暂停", "暫停", "Pause") : L("播放", "播放", "Play"))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("八音盒", "八音盒", "Music box")).font(.system(size: 13))
                    Text(MusicBox.songs[s.track % MusicBox.songs.count].name)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if s.music {
                    HStack(spacing: 5) {
                        Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                        Slider(value: $s.volume, in: 0...1).controlSize(.mini).frame(width: 78).help(L("音量", "音量", "Volume"))
                    }
                    .transition(.opacity)
                }
                Button(action: next) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(L("下一首", "下一首", "Next"))
            }
        }
    }
}

// MARK: Development pictures

/// CHUXUE_PANEL_SHOT=<dir>: draws the panel for every scene, and the desktop hints, as PNGs.
/// The unbundled binary keeps its own defaults, so the installed app's settings are untouched.
enum PanelShot {
    static func run(dir: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        let s = Settings.shared
        s.snowing = true
        let panelBG = NSColor(white: 0.17, alpha: 1)
        for id in SceneID.allCases {
            s.sceneMode = id.rawValue
            shoot(AnyView(PanelView(actions: .none)), background: panelBG, to: "\(dir)/panel_\(id.rawValue).png")
        }
        s.sceneMode = "auto"
        shoot(AnyView(PanelView(actions: .none)), background: panelBG, to: "\(dir)/panel_auto.png")
        if !Store.shared.owned {
            Store.shared.startTrial(.fireworks)
            shoot(AnyView(PanelView(actions: .none)), background: panelBG, to: "\(dir)/panel_trial.png")
            Store.shared.endTrial()
        }
        let model = CoachModel()
        for id in [SceneID.fireworks, .qixi, .snow] {
            let steps = Coach.steps(id.guide)
            for (i, g) in steps.enumerated() {
                model.show(id, gesture: g)
                shoot(AnyView(CoachView(model: model, solid: true)), background: .clear, to: "\(dir)/coach_\(id.rawValue)_\(i + 1).png", size: CoachPanel.size)
            }
        }
        model.flash(Coach.pausedText)
        shoot(AnyView(CoachView(model: model, solid: true)), background: .clear, to: "\(dir)/coach_paused.png", size: CoachPanel.size)
        exit(0)
    }

    private static func shoot(_ view: AnyView, background: NSColor, to path: String, size: NSSize? = nil) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        let fit = size ?? host.fittingSize
        let win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: fit.width, height: fit.height), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = background
        win.isOpaque = background.alphaComponent >= 1
        host.frame = NSRect(origin: .zero, size: fit)
        win.contentView = host
        win.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        if background.alphaComponent > 0, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            background.setFill(); host.bounds.fill()
            NSGraphicsContext.current = nil
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print(path, Int(fit.width), Int(fit.height))
    }
}
