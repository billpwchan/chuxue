import AppKit
import Combine
import IOKit.ps

/// Owns the world, one overlay per screen, and decides when the overlay takes the mouse.
final class Controller {
    let world = World()
    lazy var coach = Coach(world: world)
    let renderer: Renderer
    private(set) var overlays: [(panel: OverlayPanel, view: OverlayView)] = []
    private var bag = Set<AnyCancellable>()
    private var lastMouseCheck: Double = 0
    private var visible = false
    private var screensAwake = true
    private var vigil: NSObjectProtocol?

    init?(renderer: Renderer?) {
        guard let renderer else { return nil }
        self.renderer = renderer
        buildOverlays()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.world.screensChanged()
            self?.buildOverlays()
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAwake = false; self?.applyVisibility() }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAwake = true; self?.applyVisibility() }
        Settings.shared.$snowing.sink { [weak self] _ in DispatchQueue.main.async { self?.applyVisibility() } }.store(in: &bag)
        // Nothing to draw for a screen that is fully hidden (a full-screen app, the lock screen).
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let w = n.object as? OverlayPanel, self.overlays.contains(where: { $0.panel === w }) else { return }
            self.applyVisibility()
        }
        NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.applyFrameRate()
        }
        watchPowerSource()
        applyFrameRate()
        applyVisibility()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.keepVigil() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        keepVigil()
    }

    /// An idle Mac would turn its display off before midnight, so for the last half hour of the year it stays on,
    /// as long as the countdown is what the desktop is showing.
    private func keepVigil() {
        let on = Countdown.isVigil() && Settings.shared.snowing && Settings.shared.targetScene == .countdown
            && overlays.contains { !$0.view.isPaused }
        if on, vigil == nil {
            vigil = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "New Year's Eve countdown")
        } else if !on, let v = vigil {
            ProcessInfo.processInfo.endActivity(v)
            vigil = nil
        }
    }

    private func buildOverlays() {
        for o in overlays { o.view.isPaused = true; o.panel.orderOut(nil) }
        overlays = []
        let primary = NSScreen.screens.first?.frame.height ?? 1080
        for screen in NSScreen.screens {
            let panel = OverlayPanel(screen: screen)
            let rect = CGRect(x: screen.frame.minX, y: primary - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size), renderer: renderer, controller: self,
                                   screenRect: rect, scale: screen.backingScaleFactor)
            panel.contentView = view
            overlays.append((panel, view))
        }
        visible = false
        applyVisibility()
        applyFrameRate()
    }

    func applyVisibility() {
        let want = (Settings.shared.snowing || world.fade > 0.001) && screensAwake
        for o in overlays {
            if want { o.panel.orderFrontRegardless() } else { o.panel.orderOut(nil) }
            o.view.isPaused = !want || (o.panel.isVisible && !o.panel.occlusionState.contains(.visible))
        }
        visible = want
    }

    /// Half the frames on battery or in Low Power Mode; snow still reads as snow at 30 fps.
    private func applyFrameRate() {
        let fps = ProcessInfo.processInfo.isLowPowerModeEnabled || Controller.onBattery() ? 30 : 60
        for o in overlays { o.view.preferredFramesPerSecond = fps }
    }

    private static func onBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPMBatteryPowerKey
    }

    private func watchPowerSource() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<Controller>.fromOpaque(ctx).takeUnretainedValue().applyFrameRate()
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    }

    private var lastTickTime: Double = 0
    func tick() {
        let now = CACurrentMediaTime()
        guard now - lastTickTime > 0.004 else { return }
        lastTickTime = now
        world.advance(to: now)
        coach.tick(now: now)
        if !Settings.shared.snowing && world.fade <= 0.001 && visible { applyVisibility() }
        updateMouse()
    }

    private func updateMouse() {
        let c = world.cursor
        let interactive = world.playMode || world.cast.dragging || world.cast.hitTest(c) != nil
        for o in overlays {
            let inside = o.view.screenRect.contains(CGPoint(x: CGFloat(c.x), y: CGFloat(c.y)))
            let take = interactive && inside
            if o.panel.ignoresMouseEvents == take { o.panel.ignoresMouseEvents = !take }
        }
    }

    func mouseDown() {
        let p = world.cursor
        if world.playMode { world.userClick(at: p); return }
        _ = world.cast.grab(at: p)
    }

    func mouseUp() { world.cast.release() }
}
