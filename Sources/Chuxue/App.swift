import AppKit
import SwiftUI
import Combine

@main
enum Main {
    static func main() {
        if let out = ProcessInfo.processInfo.environment["CHUXUE_ICON_OUT"] { IconRender.run(out: out) }
        if let dir = ProcessInfo.processInfo.environment["CHUXUE_FILM"] {
            _ = NSApplication.shared
            Film.run(dir: dir)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: Controller?
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    let music = MusicBox()
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = Controller(renderer: Renderer())

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuIcon.make()
        statusItem.button?.toolTip = L("初雪", "初雪", "Chuxue")
        statusItem.button?.setAccessibilityLabel(L("初雪", "初雪", "Chuxue"))
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)

        popover.behavior = .transient
        popover.animates = true
        let panel = PanelView(actions: PanelActions(
            shake: { [weak self] in self?.controller?.world.shakeAll() },
            nextTrack: { [weak self] in
                let s = Settings.shared
                s.track = (s.track + 1) % MusicBox.songs.count
                if s.music { self?.music.play(track: s.track) }
            },
            openAccessibility: {
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            },
            quit: { NSApp.terminate(nil) }))
        popover.contentViewController = NSHostingController(rootView: panel)

        let s = Settings.shared
        music.setVolume(s.volume)
        music.onTrackChange = { i in DispatchQueue.main.async { Settings.shared.track = i } }
        s.$music.dropFirst().sink { [weak self] on in
            if on { self?.music.play(track: Settings.shared.track) } else { self?.music.stop() }
        }.store(in: &bag)
        s.$volume.sink { [weak self] v in self?.music.setVolume(v) }.store(in: &bag)
        if s.music { music.play(track: s.track) }

        // The first launch shows where the controls live: a menu bar icon is easy to miss.
        let firstRun = !UserDefaults.standard.bool(forKey: "welcomed")
        if firstRun || ProcessInfo.processInfo.environment["CHUXUE_OPEN_PANEL"] != nil {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now() + (firstRun ? 2.5 : 1.2)) { [weak self] in self?.togglePanel() }
        }
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(nil) } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

enum MenuIcon {
    /// A six-armed dendrite drawn as a template so it follows the menu bar's tint.
    static func make() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let path = NSBezierPath()
            path.lineWidth = 1.35
            path.lineCapStyle = .round
            let R: CGFloat = 7.4
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3 + .pi / 2
                let d = CGVector(dx: cos(a), dy: sin(a))
                path.move(to: c)
                path.line(to: NSPoint(x: c.x + d.dx * R, y: c.y + d.dy * R))
                for (pos, len) in [(0.5, 2.6), (0.78, 1.7)] as [(CGFloat, CGFloat)] {
                    let b = NSPoint(x: c.x + d.dx * R * pos, y: c.y + d.dy * R * pos)
                    for s in [-1.0, 1.0] as [CGFloat] {
                        let ba = a + s * .pi / 3
                        path.move(to: b)
                        path.line(to: NSPoint(x: b.x + cos(ba) * len, y: b.y + sin(ba) * len))
                    }
                }
            }
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }
}
