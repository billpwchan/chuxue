// Renders the film's two app windows as real AppKit windows (dark appearance), placed far off
// screen so they never show, and captures each with `screencapture -l` into <out>/win_*.png.
//   swiftc -O scripts/dev/windows.swift -o /tmp/chuxue-windows && /tmp/chuxue-windows <out-dir> [command]
import AppKit
import SwiftUI

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "build/film"
let command = args.count > 2 ? args[2] : "brew install --cask billpwchan/tap/chuxue"
// CHUXUE_FILM_ZH=1: the Notes window as it reads on a Simplified Chinese Mac
let zh = ProcessInfo.processInfo.environment["CHUXUE_FILM_ZH"] != nil
func t(_ en: String, _ hans: String) -> String { zh ? hans : en }

struct NotesView: View {
    var body: some View {
        NavigationSplitView {
            List(selection: .constant("winter")) {
                Section("iCloud") {
                    Label(t("Notes", "备忘录"), systemImage: "folder").tag("notes")
                    Label(t("Seasons", "四季"), systemImage: "folder").tag("winter")
                    Label(t("Recipes", "食谱"), systemImage: "folder").tag("recipes")
                }
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            VStack(alignment: .leading, spacing: 14) {
                Text(t("24 December 2026 at 21:40", "2026年12月24日 21:40"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Text(t("Next year", "明年"))
                    .font(.system(size: 24, weight: .bold))
                VStack(alignment: .leading, spacing: 9) {
                    row(t("First snow on the Dock", "看 Dock 上的初雪"), done: true)
                    row(t("Count down to 2027", "倒数 2027"), done: false)
                    row(t("Cherry blossom in April", "四月去看樱花"), done: false)
                    row(t("Fireworks festival in August", "八月的花火大会"), done: false)
                    row(t("Mooncakes under a full moon", "中秋赏月吃月饼"), done: false)
                }
                .font(.system(size: 14))
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.top, 10)
        }
    }

    func row(_ text: String, done: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.orange : Color.secondary)
                .font(.system(size: 15))
            Text(text).foregroundStyle(done ? .secondary : .primary).strikethrough(done, color: .secondary)
        }
    }
}

struct TerminalView: View {
    let command: String

    func prompt(_ cmd: String) -> some View {
        HStack(spacing: 0) {
            Text("~ ").foregroundStyle(Color(red: 0.45, green: 0.8, blue: 1))
            Text("% ").foregroundStyle(.white.opacity(0.75))
            Text(cmd).foregroundStyle(.white)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Group {
                Text("Last login: Thu Dec 24 21:38:02 on ttys001").foregroundStyle(.white.opacity(0.75))
                prompt(command)
                Text("==> Downloading Chuxue-2.0.0.dmg").foregroundStyle(.white.opacity(0.75))
                Text("==> Installing Cask chuxue").foregroundStyle(.white.opacity(0.75))
                Text("==> Moving App 'Chuxue.app' to '/Applications/Chuxue.app'").foregroundStyle(.white.opacity(0.75))
                (Text("chuxue was successfully installed!").foregroundStyle(Color(red: 0.55, green: 0.9, blue: 0.55)))
                prompt("open -a Chuxue")
                prompt("▌")
            }
            .font(.system(size: 12.5, design: .monospaced))
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.11, green: 0.11, blue: 0.125))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func makeWindow<V: View>(_ view: V, title: String, size: NSSize, toolbar: Bool) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                     backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .darkAqua)
    w.title = title
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: view)
    if toolbar {
        let tb = NSToolbar(identifier: "t")
        w.toolbar = tb
        w.toolbarStyle = .unified
        w.titleVisibility = .hidden
    }
    w.setFrame(NSRect(x: -30000, y: 2000, width: size.width, height: size.height), display: true)
    w.orderFront(nil)
    w.setFrame(NSRect(x: -30000, y: 2000, width: size.width, height: size.height), display: true)
    return w
}

let notes = makeWindow(NotesView(), title: t("Next year", "明年"), size: NSSize(width: 520, height: 340), toolbar: true)
let term = makeWindow(TerminalView(command: command), title: "chuxue — -zsh — 80×20", size: NSSize(width: 500, height: 270), toolbar: false)

DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    var failed = false
    for (name, w) in [("notes", notes), ("terminal", term)] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(w.windowNumber)", "\(out)/win_\(name).png"]
        try? p.run(); p.waitUntilExit()
        print(name, w.frame, p.terminationStatus)
        failed = failed || p.terminationStatus != 0
    }
    // screencapture can't see windows while the screen is locked or without Screen Recording access.
    if failed { FileHandle.standardError.write("windows: capture failed; is the screen locked?\n".data(using: .utf8)!) }
    exit(failed ? 1 : 0)
}
app.run()
