import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

@main
enum Main {
    static func main() {
        if let out = ProcessInfo.processInfo.environment["CHUXUE_ICON_OUT"] { IconRender.run(out: out) }
        if let dir = ProcessInfo.processInfo.environment["CHUXUE_PANEL_SHOT"] { PanelShot.run(dir: dir) }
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
    /// Nobody to hear it: the screen is locked or the displays sleep.
    private var away = false

    /// Never shown (the app has no menu bar of its own), but it is what makes ⌘V, ⌘C and ⌘A work in the panel's text field.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(item)
        return main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = Controller(renderer: Renderer())
        NSApp.mainMenu = Self.editMenu()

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
            countdown: { [weak self] in self?.controller?.world.countdown.rehearse() },
            nextTrack: { [weak self] in
                let s = Settings.shared
                s.track = (s.track + 1) % MusicBox.songs.count
                if s.music && s.snowing && s.targetScene.hasCarols { self?.music.play(track: s.track) }
            },
            openAccessibility: {
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            },
            quit: { NSApp.terminate(nil) }))
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host

        Hotkey.register {
            let s = Settings.shared
            s.snowing.toggle()
            if !s.snowing { (NSApp.delegate as? AppDelegate)?.controller?.coach.flash(Coach.pausedText) }
        }

        let s = Settings.shared
        music.setVolume(s.volume)
        music.onTrackChange = { i in DispatchQueue.main.async { Settings.shared.track = i } }
        s.$music.dropFirst().sink { [weak self] on in
            DispatchQueue.main.async { self?.syncMusic() }
        }.store(in: &bag)
        s.$sceneMode.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncMusic() }
        }.store(in: &bag)
        Store.shared.$trial.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncMusic() }
        }.store(in: &bag)
        s.$snowing.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncMusic() }
        }.store(in: &bag)
        let dnc = DistributedNotificationCenter.default()
        let ws = NSWorkspace.shared.notificationCenter
        for (center, name, gone) in [(dnc, Notification.Name("com.apple.screenIsLocked"), true),
                                     (dnc, Notification.Name("com.apple.screenIsUnlocked"), false),
                                     (ws, NSWorkspace.screensDidSleepNotification, true),
                                     (ws, NSWorkspace.screensDidWakeNotification, false)] as [(NotificationCenter, Notification.Name, Bool)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.away = gone; self?.syncMusic() }
        }
        s.$volume.sink { [weak self] v in self?.music.setVolume(v) }.store(in: &bag)
        s.$language.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.statusItem.button?.toolTip = L("初雪", "初雪", "Chuxue")
                self?.statusItem.button?.setAccessibilityLabel(L("初雪", "初雪", "Chuxue"))
            }
        }.store(in: &bag)
        syncMusic()

        // The first launch is the app's own first snow, from bare ground. The panel follows once it
        // has begun, to show where the controls live: a menu bar icon is easy to miss.
        let firstRun = !UserDefaults.standard.bool(forKey: "welcomed")
        if firstRun { controller?.world.beginFirstSnow() }
        if firstRun || ProcessInfo.processInfo.environment["CHUXUE_OPEN_PANEL"] != nil {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now() + (firstRun ? 14 : 1.2)) { [weak self] in
                if self?.popover.isShown == false { self?.togglePanel() }
            }
        }
    }

    /// chuxue://redeem/<key>, from the receipt.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "chuxue" {
            if Store.shared.redeem(url.absoluteString) {
                CollectionBoxState.shared.thank()
                if !popover.isShown { togglePanel() }
            }
        }
    }

    /// Carols play only while a winter scene is on, the music box is switched on, and someone is there.
    private func syncMusic() {
        let s = Settings.shared
        let want = s.music && s.snowing && !away && s.targetScene.hasCarols
        if want && !music.playing { music.play(track: s.track) } else if !want && music.playing { music.stop() }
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

/// ⌃⌥⌘S anywhere pauses or resumes. Carbon hot keys need no Accessibility permission.
enum Hotkey {
    private static var ref: EventHotKeyRef?
    private static var action: (() -> Void)?

    static func register(_ action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { Hotkey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4348_5855), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey | optionKey | controlKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}
