import AppKit
import ApplicationServices

struct Win {
    let id: UInt32
    let rect: CGRect
}

/// Reads what is on screen: app windows (front to back) and the Dock platter, in global
/// top-left coordinates (CG space). Nothing here needs a permission: window bounds are public
/// and the Dock is rebuilt from its preferences. Accessibility, when granted, gives the exact frame.
final class Desk {
    private(set) var windows: [Win] = []
    private(set) var dock: CGRect?
    private(set) var screens: [CGRect] = []
    private(set) var menuBarBottom: [CGFloat] = []
    private var lastDockQuery: Double = -10
    private let ownPID = getpid()

    // The Dock's AXList frame sits a little above the visible glass platter.
    private let platterTopInset: CGFloat = 5.5

    /// A fixed desktop for offscreen filming; while set, nothing is read from the real screen.
    private(set) var staged = false
    private var stagedDockSeen: CGRect??

    func stage(screens: [CGRect], menuBar: CGFloat, dock: CGRect?, windows: [Win]) {
        staged = true
        GlobalGeometry.primaryHeight = screens.first?.height ?? 1080
        self.screens = screens
        menuBarBottom = screens.map { $0.minY + menuBar }
        self.dock = dock
        self.windows = windows
    }

    func refreshScreens() {
        guard !staged else { return }
        let primary = NSScreen.screens.first?.frame.height ?? 1080
        GlobalGeometry.primaryHeight = primary
        screens = NSScreen.screens.map { s in
            CGRect(x: s.frame.minX, y: primary - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        }
        menuBarBottom = NSScreen.screens.map { s in
            let top = primary - s.frame.maxY
            let inset = s.frame.maxY - s.visibleFrame.maxY
            return top + max(inset, s.safeAreaInsets.top, 24)
        }
    }

    func pollWindows() {
        guard !staged else { return }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        var out: [Win] = []
        out.reserveCapacity(list.count)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0 || layer == 3 else { continue }
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID else { continue }
            if let a = w[kCGWindowAlpha as String] as? Double, a < 0.05 { continue }
            guard let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd) else { continue }
            if r.width < 120 || r.height < 60 { continue }
            let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            out.append(Win(id: id, rect: r))
        }
        windows = out
    }

    /// Returns true when the Dock rect changed.
    @discardableResult
    func pollDock(now: Double) -> Bool {
        if staged {
            defer { stagedDockSeen = .some(dock) }
            return stagedDockSeen.map { $0 != dock } ?? true
        }
        guard now - lastDockQuery > 1.0 else { return false }
        lastDockQuery = now
        let trusted = AXIsProcessTrusted()
        if Settings.shared.axTrusted != trusted { Settings.shared.axTrusted = trusted }
        let old = dock
        dock = (trusted ? axDock() : nil) ?? estimatedDock()
        return old != dock
    }

    private func axDock() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 0.15)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids) == .success,
              let children = kids as? [AXUIElement] else { return nil }
        for k in children {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(k, kAXRoleAttribute as CFString, &role)
            guard (role as? String) == "AXList" else { continue }
            var pos: CFTypeRef?, size: CFTypeRef?
            AXUIElementCopyAttributeValue(k, kAXPositionAttribute as CFString, &pos)
            AXUIElementCopyAttributeValue(k, kAXSizeAttribute as CFString, &size)
            var p = CGPoint.zero, s = CGSize.zero
            if let pos { AXValueGetValue(pos as! AXValue, .cgPoint, &p) }
            if let size { AXValueGetValue(size as! AXValue, .cgSize, &s) }
            guard s.width > s.height, s.width > 40 else { return nil }   // side Dock: no shelf
            let r = CGRect(x: p.x, y: p.y + platterTopInset, width: s.width, height: s.height - platterTopInset)
            guard screens.contains(where: { $0.insetBy(dx: 0, dy: 4).contains(CGPoint(x: r.midX, y: r.minY)) }) else { return nil }
            return r
        }
        return nil
    }

    /// Rebuilds the Dock's width from its own preferences: Finder, pinned apps, the recent and
    /// running section, stacks and the Trash, at the measured pitch of a tile (1.04 × tilesize)
    /// and a separator (0.468 × tilesize). Matches the Accessibility frame within a point.
    private func estimatedDock() -> CGRect? {
        let prefs = UserDefaults(suiteName: "com.apple.dock")
        if let o = prefs?.string(forKey: "orientation"), o != "bottom" { return nil }
        if prefs?.bool(forKey: "autohide") == true { return nil }
        func ids(_ key: String) -> [String] {
            ((prefs?.array(forKey: key) as? [[String: Any]]) ?? []).map {
                (($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String) ?? ""
            }
        }
        let pinnedTiles = (prefs?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        var pinnedWidth: CGFloat = 0
        for t in pinnedTiles {
            switch t["tile-type"] as? String {
            case "small-spacer-tile": pinnedWidth += 0.5
            default: pinnedWidth += 1
            }
        }
        let pinned = Set(ids("persistent-apps"))
        var extra = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
            .filter { !pinned.contains($0) && $0 != "com.apple.finder" })
        let showRecents = prefs?.object(forKey: "show-recents") as? Bool ?? true
        if showRecents {
            for id in ids("recent-apps").prefix(3) where !id.isEmpty && !pinned.contains(id) { extra.insert(id) }
        }
        let others = CGFloat((prefs?.array(forKey: "persistent-others") ?? []).count)
        let tiles = 1 + pinnedWidth + CGFloat(extra.count) + others + 1
        let separators: CGFloat = extra.isEmpty ? 1 : 2

        for (i, s) in NSScreen.screens.enumerated() where i < screens.count {
            let area = s.visibleFrame.minY - s.frame.minY
            guard area > 20 else { continue }
            let tile = CGFloat(prefs?.object(forKey: "tilesize") as? Double ?? 48).clamped(16, 128)
            let width = min(tiles * tile * 1.0397 + separators * tile * 0.468 + 5, screens[i].width - 8)
            let bottom = screens[i].maxY
            return CGRect(x: screens[i].midX - width / 2, y: bottom - area + 1.7, width: width, height: area - 6)
        }
        return nil
    }
}

extension CGFloat {
    func clamped(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(Swift.max(self, a), b) }
}
