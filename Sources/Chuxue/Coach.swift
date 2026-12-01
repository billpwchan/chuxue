import AppKit
import SwiftUI

/// The desktop's own hints. The first few times a scene settles in, a quiet pill above the Dock
/// says what holding ⌥ does there, then what a click adds, and goes once the hand has tried it.
final class Coach {
    enum Stage { case none, hold, click, flash }

    static let maxShows = 3
    static let pausedText = L("已暂停 · ⌃⌥⌘S 继续", "已暫停 · ⌃⌥⌘S 繼續", "Paused · ⌃⌥⌘S to resume")

    private let world: World
    private let model = CoachModel()
    private lazy var panel = CoachPanel(model: model)
    private let d = UserDefaults.standard

    private var scene: SceneID?
    private var settledAt = 0.0
    private var shownThisRun: Set<SceneID> = []
    private var stage = Stage.none
    private var stageAt = 0.0
    private var heldFor = 0.0
    private var clicksAt = 0
    private var last = 0.0
    private var flashID = 0

    /// Development runs read the steps here.
    var log: ((String) -> Void)?

    init(world: World) { self.world = world }

    func tick(now: Double) {
        let dt = now - last
        guard dt >= 0.1 else { return }
        last = now
        // The pause notice goes as soon as the scene is back.
        if stage == .flash { if world.settings.snowing { hide() }; return }

        let s = world.settings
        let current = world.scene
        if current != scene { scene = current; settledAt = now; if stage != .none { hide() } }
        let settled = s.snowing && current == s.targetScene && world.fade > 0.95
        guard settled else { if stage != .none { hide() }; settledAt = now; return }

        switch stage {
        case .none:
            guard now - settledAt > 4, !shownThisRun.contains(current), !done(current),
                  d.integer(forKey: key(current, "shown")) < Coach.maxShows, canPlay(current) else { return }
            shownThisRun.insert(current)
            d.set(d.integer(forKey: key(current, "shown")) + 1, forKey: key(current, "shown"))
            begin(current.guide.hold != nil ? .hold : .click, now: now)
        case .hold:
            heldFor = world.playMode ? heldFor + dt : 0
            if world.clicks > clicksAt { finish(current) }
            else if heldFor > 0.9 { begin(.click, now: now) }
            else if now - stageAt > 12 { hide() }
        case .click:
            if world.clicks > clicksAt { finish(current) }
            else if now - stageAt > 14 { hide() }
        case .flash:
            break
        }
    }

    /// A one-line notice that fades on its own, such as the pause hotkey's answer.
    func flash(_ text: String) {
        flashID += 1
        let id = flashID
        stage = .flash
        withAnimation(.easeInOut(duration: 0.25)) { model.flash(text) }
        present()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self, self.flashID == id, self.stage == .flash else { return }
            self.hide()
        }
    }

    // MARK: Steps

    private func begin(_ next: Stage, now: Double) {
        guard let scene else { return }
        let first = stage == .none
        stage = next
        stageAt = now
        heldFor = 0
        clicksAt = world.clicks
        withAnimation(.easeInOut(duration: 0.3)) { model.show(scene, stage: next) }
        log?("\(scene.rawValue) \(next): \(model.lead) ⌥ \(model.trail) · \(model.text)")
        if first { present() }
    }

    private func finish(_ id: SceneID) {
        log?("\(id.rawValue) done")
        d.set(true, forKey: key(id, "done"))
        hide(after: 0.8)
    }

    private func hide(after delay: Double = 0) {
        if stage != .none { log?("hide") }
        stage = .none
        flashID += 1
        let id = flashID
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.flashID == id else { return }
            self.panel.dismiss()
        }
    }

    private func present() {
        panel.present(at: anchor())
    }

    /// Bottom centre of the pill: well above the Dock, clear of the residents standing on it.
    private func anchor() -> NSPoint {
        let primary = CGFloat(GlobalGeometry.primaryHeight)
        if let st = world.stage, st.kind == .dock {
            return NSPoint(x: (CGFloat(st.x0) + CGFloat(st.x1)) / 2, y: primary - CGFloat(st.y) + 104)
        }
        let f = NSScreen.main?.visibleFrame ?? .zero
        return NSPoint(x: f.midX, y: f.minY + 104)
    }

    private func canPlay(_ id: SceneID) -> Bool { id.hasSnowmen ? world.settings.snowmen : true }
    private func done(_ id: SceneID) -> Bool { d.bool(forKey: key(id, "done")) }
    private func key(_ id: SceneID, _ what: String) -> String { "coach.\(id.rawValue).\(what)" }
}

final class CoachModel: ObservableObject {
    @Published var lead = ""
    @Published var keyed = false
    @Published var trail = ""
    @Published var text = ""
    @Published var version = 0

    func show(_ id: SceneID, stage: Coach.Stage) {
        let g = id.guide
        keyed = true
        lead = L("按住", "按住", "Hold")
        if stage == .hold, let hold = g.hold {
            trail = ""
            text = hold
        } else {
            trail = L("点一下", "點一下", "and click")
            text = g.click
        }
        version += 1
    }

    func flash(_ line: String) {
        keyed = false
        lead = ""
        trail = ""
        text = line
        version += 1
    }
}

struct CoachView: View {
    @ObservedObject var model: CoachModel
    /// Development pictures cannot draw the live blur, so they get a flat fill.
    var solid = false

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if model.keyed {
                    Text(model.lead).foregroundStyle(.white.opacity(0.62))
                    CoachKey()
                    if !model.trail.isEmpty { Text(model.trail).foregroundStyle(.white.opacity(0.62)) }
                    Capsule().fill(.white.opacity(0.22)).frame(width: 1, height: 13).padding(.horizontal, 3)
                }
                Text(model.text).foregroundStyle(.white)
            }
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background {
                ZStack {
                    if solid { Color(white: 0.12, opacity: 0.82) } else { HUDBlur(); Color.black.opacity(0.28) }
                }
                .clipShape(Capsule())
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.13), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
            .id(model.version)
            .transition(.opacity)
        }
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

private struct CoachKey: View {
    var body: some View {
        Text("⌥")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(minWidth: 22, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.16)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
    }
}

private struct HUDBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A click-through window over the overlays that holds the pill; the pill sits at its bottom centre.
final class CoachPanel: NSPanel {
    static let size = NSSize(width: 640, height: 72)
    private var shown = false

    init(model: CoachModel) {
        super.init(contentRect: NSRect(origin: .zero, size: CoachPanel.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        let host = NSHostingView(rootView: CoachView(model: model))
        host.frame = NSRect(origin: .zero, size: CoachPanel.size)
        contentView = host
        alphaValue = 0
    }

    func present(at bottomCentre: NSPoint) {
        let target = NSRect(x: bottomCentre.x - CoachPanel.size.width / 2, y: bottomCentre.y - 14,
                            width: CoachPanel.size.width, height: CoachPanel.size.height)
        if !shown {
            shown = true
            setFrame(target.offsetBy(dx: 0, dy: -8), display: false)
            orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
    }

    func dismiss() {
        guard shown else { return }
        shown = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.shown else { return }
            self.orderOut(nil)
        })
    }
}
