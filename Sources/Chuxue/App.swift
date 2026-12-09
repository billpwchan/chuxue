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

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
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
        if Install.moveToApplications() { return }
        Install.quitOtherCopies()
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
        popover.delegate = self
        let panel = PanelView(actions: PanelActions(
            shake: { [weak self] in self?.controller?.world.shakeAll() },
            countdown: { [weak self] in self?.controller?.world.countdown.rehearse() },
            nextTrack: { [weak self] in
                let s = Settings.shared
                s.track = (s.track + 1) % MusicBox.songs.count
                if s.music && s.snowing && s.targetScene.hasCarols { self?.music.play(track: s.track) }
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
                if self?.popover.isShown == false { self?.showPanel() }
            }
        }
    }

    /// Opening the app again (Finder, Spotlight, Apps) brings up the panel: the menu bar icon
    /// may be hidden behind the notch or the menu bar's own settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    /// chuxue://redeem/<key>, from the receipt.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "chuxue" {
            if Store.shared.redeem(url.absoluteString) {
                CollectionBoxState.shared.thank()
                showPanel()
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
        guard let item = statusItem, let button = item.button else { return }
        if popover.isShown { popover.performClose(nil) } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Opens the panel without a click on the icon: under the icon when it shows, otherwise under the
    /// right end of the menu bar, since the icon may sit behind the notch or be hidden in the menu bar's settings.
    private func showPanel() {
        guard let item = statusItem, let button = item.button, !popover.isShown else { return }
        if Self.showing(button) {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        } else {
            guard let screen = NSScreen.main, let anchor = panelAnchor.contentView else { return }
            let top = screen.visibleFrame.maxY
            panelAnchor.setFrame(NSRect(x: screen.visibleFrame.maxX - 190, y: top - 1, width: 1, height: 1), display: false)
            panelAnchor.orderFrontRegardless()
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) { panelAnchor.orderOut(nil) }

    private lazy var panelAnchor: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: .borderless, backing: .buffered, defer: true)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.level = .statusBar
        w.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        return w
    }()

    private static func showing(_ button: NSStatusBarButton) -> Bool {
        guard let w = button.window, w.isVisible, w.occlusionState.contains(.visible),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(w.frame) }) else { return false }
        // On a notched display, icons pushed left of the notch's right edge are hidden behind it.
        if screen.safeAreaInsets.top > 0, let right = screen.auxiliaryTopRightArea, w.frame.minX < right.minX { return false }
        return true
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

/// Where the app runs from. Opened straight from the disk image (or from a folder macOS translocates),
/// it would vanish when the image is ejected and could not open at login.
enum Install {
    private static var bundled: Bool { Bundle.main.bundleIdentifier != nil }

    /// Offers to copy the app into Applications and relaunch it from there.
    /// Returns true when the copy was launched and this instance is about to quit.
    static func moveToApplications() -> Bool {
        let here = Bundle.main.bundleURL
        let readOnly = (try? here.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
        guard bundled, here.path.contains("/AppTranslocation/") || (here.path.hasPrefix("/Volumes/") && readOnly) else { return false }
        NSApp.activate()
        let ask = NSAlert()
        ask.messageText = L("把初雪移到「应用程序」文件夹？", "把初雪移到「應用程式」檔案夾？", "Move Chuxue to Applications?")
        ask.informativeText = L("它现在是从安装盘里直接打开的。移过去以后，推出安装盘也能继续用。",
                                "它現在是從安裝碟裡直接打開的。移過去以後，退出安裝碟也能繼續用。",
                                "It is running straight from the disk image. Once moved, it keeps working after you eject the image.")
        ask.addButton(withTitle: L("移到应用程序", "移到應用程式", "Move to Applications"))
        ask.addButton(withTitle: L("不用了", "不用了", "Not Now"))
        guard ask.runModal() == .alertFirstButtonReturn else { return false }

        let fm = FileManager.default
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let folder = fm.isWritableFile(atPath: system.path) ? system : fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let dest = folder.appendingPathComponent("Chuxue.app")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
            try fm.copyItem(at: here, to: dest)
        } catch {
            let fail = NSAlert()
            fail.messageText = L("没能移过去", "沒能移過去", "Couldn’t move it")
            fail.informativeText = L("请把安装盘里的初雪拖到「应用程序」文件夹，再从那里打开。",
                                     "請把安裝碟裡的初雪拖到「應用程式」檔案夾，再從那裡打開。",
                                     "Drag Chuxue from the disk image into Applications, then open it from there.")
            fail.runModal()
            return false
        }
        // This copy was already opened by the user, so the moved one needn't ask macOS again.
        clearQuarantine(dest)
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: dest, configuration: config) { _, error in
            DispatchQueue.main.async {
                if error == nil { NSApp.terminate(nil); return }
                let fail = NSAlert()
                fail.messageText = L("已经移过去了", "已經移過去了", "Moved")
                fail.informativeText = L("请从「应用程序」文件夹打开初雪。", "請從「應用程式」檔案夾打開初雪。", "Open Chuxue from your Applications folder.")
                fail.runModal()
                NSApp.terminate(nil)
            }
        }
        return true
    }

    /// A second copy started from somewhere else (a newer disk image, say) replaces the running one.
    static func quitOtherCopies() {
        guard bundled, let id = Bundle.main.bundleIdentifier else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app != .current {
            kill(app.processIdentifier, SIGTERM)
        }
    }

    private static func clearQuarantine(_ url: URL) {
        let name = "com.apple.quarantine"
        removexattr(url.path, name, XATTR_NOFOLLOW)
        guard let items = FileManager.default.enumerator(atPath: url.path) else { return }
        for case let rel as String in items {
            removexattr(url.appendingPathComponent(rel).path, name, XATTR_NOFOLLOW)
        }
    }
}
