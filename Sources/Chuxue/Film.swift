import AppKit
import Metal

/// `CHUXUE_FILM=<dir>` films a scripted scene offscreen: the real world, cast and shaders on a
/// staged 1280×800 desktop (wallpaper, two app windows, a Dock of system icons, the menu bar and
/// the pointer), stepped at exactly 60 fps and piped to ffmpeg. Inputs, from scripts/film.sh:
/// <dir>/wallpaper.png, <dir>/win_notes.png, <dir>/win_terminal.png.
enum Film {
    // CHUXUE_FILM_SIZE=<w>x<h> stages a desktop of another shape, for the 2:1 social card.
    private static let size = (ProcessInfo.processInfo.environment["CHUXUE_FILM_SIZE"] ?? "1280x800").split(separator: "x").compactMap { Double($0) }
    static let W = CGFloat(size.first ?? 1280), H = CGFloat(size.count > 1 ? size[1] : 800), S: CGFloat = 2
    static let fps = 60.0
    // CHUXUE_FILM_ZH: the menu bar of a Simplified Chinese Mac, for the 闲鱼 listing
    private static let zh = ProcessInfo.processInfo.environment["CHUXUE_FILM_ZH"] != nil
    private static var elapsed = 0.0

    static func run(dir: String) -> Never {
        guard let r = Renderer() else { fail("no Metal") }
        rng = RNG(seed: UInt64(ProcessInfo.processInfo.environment["CHUXUE_FILM_SEED"] ?? "7") ?? 7)
        // CHUXUE_FILM_TRIAL (with CHUXUE_OWNED=0): the scene plays as a free user's trial, on the film's clock.
        // CHUXUE_FILM_CLOCK=<ISO local time>: what the Mac's clock says as filming starts, to rehearse a real New Year's Eve in auto.
        let iso = DateFormatter(); iso.locale = Locale(identifier: "en_US_POSIX"); iso.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let filmStart = ProcessInfo.processInfo.environment["CHUXUE_FILM_CLOCK"].flatMap(iso.date) ?? Date()
        Store.clock = { filmStart.addingTimeInterval(elapsed) }
        if ProcessInfo.processInfo.environment["CHUXUE_FILM_TRIAL"] != nil, let id = SceneID(rawValue: Settings.shared.sceneMode) {
            Store.shared.startTrial(id)
        }
        let world = World()

        let screen = CGRect(x: 0, y: 0, width: W, height: H)
        let menuBar: CGFloat = 25
        let apps = ["com.apple.finder", "com.apple.Safari", "com.apple.MobileSMS", "com.apple.mail", "com.apple.Maps", "com.apple.Photos",
                    "com.apple.FaceTime", "com.apple.iCal", "com.apple.Notes", "com.apple.Music", "com.apple.AppStore", "com.apple.systempreferences",
                    "com.apple.Terminal"]
        let running: Set<Int> = [0, 8, 12]
        let tile: CGFloat = 60
        let pitch = tile * 1.0397, sep = tile * 0.468
        let dockW = CGFloat(apps.count + 1) * pitch + sep + 5
        let platter = CGRect(x: (W - dockW) / 2, y: H - 8 - tile * 1.2, width: dockW, height: tile * 1.2)

        // CHUXUE_FILM_NOTES=<x>,<y>: only the Notes window, at that origin, for the portrait listing pictures
        let lone = ProcessInfo.processInfo.environment["CHUXUE_FILM_NOTES"]?.split(separator: ",").compactMap { Double($0) }
        let notes = CGRect(x: lone?.first ?? 64, y: lone?.last ?? 96, width: 520, height: 340)
        var term = CGRect(x: 500, y: 250, width: 500, height: 270)
        // CHUXUE_FILM_BARE: an empty desktop, for the scene pictures in the panel
        let bare = ProcessInfo.processInfo.environment["CHUXUE_FILM_BARE"] != nil
        func stage() {
            world.desk.stage(screens: [screen], menuBar: menuBar, dock: platter,
                             windows: bare ? [] : lone != nil ? [Win(id: 1, rect: notes)] : [Win(id: 2, rect: term), Win(id: 1, rect: notes)])
        }
        stage()
        world.screensChanged()

        // Inputs
        func load(_ name: String) -> NSImage {
            guard let i = NSImage(contentsOfFile: "\(dir)/\(name)") else { fail("missing \(dir)/\(name)") }
            return i
        }
        let wallpaper = load("wallpaper.png")
        let notesImg = bare ? nil : load("win_notes.png"), termImg = bare ? nil : load("win_terminal.png")

        let pw = Int(W * S), ph = Int(H * S)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: S, y: -S)
        ctx.interpolationQuality = .high
        let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = ns

        let dockImg = renderDock(apps: apps, running: running, platter: platter, tile: tile, pitch: pitch, sep: sep, wallpaper: wallpaper)
        var menuImg = renderMenuBar(height: menuBar), struck = false

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: pw, height: ph, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        let tex = r.device.makeTexture(descriptor: desc)!
        let arena = FrameArena(device: r.device)
        let region = MTLRegionMake2D(0, 0, pw, ph)

        // Pointer state and the script
        var cur = V2(Float(W) + 60, Float(H) * 0.55)
        var down = false, option = false
        var t = 1000.0
        // CHUXUE_FILM_COACH: run the desktop hints against the script and print what they do.
        var coach: Coach?
        if ProcessInfo.processInfo.environment["CHUXUE_FILM_COACH"] != nil {
            coach = Coach(world: world)
            coach?.log = { [unowned world] line in print(String(format: "coach %6.2f", world.time), line) }
        }
        var wasDown = false
        func step() {
            world.scripted = (cur, option, down)
            // A press in play mode reaches the world the way Controller.mouseDown sends it.
            if down && !wasDown && world.playMode { world.userClick(at: cur) }
            wasDown = down
            t += 1 / fps
            elapsed += 1 / fps
            world.advance(to: t)
            if !struck, world.countdown.struck { struck = true; menuImg = renderMenuBar(height: menuBar, struck: true) }
            coach?.tick(now: t)
        }

        if ProcessInfo.processInfo.environment["CHUXUE_FIRST_SNOW"] != nil { world.beginFirstSnow() }
        // CHUXUE_FILM_PICKS=<ISO local time>,<scene>,<scene>…: these cards clicked in the panel then, 20 s apart, before the film's day.
        if let picks = ProcessInfo.processInfo.environment["CHUXUE_FILM_PICKS"]?.split(separator: ",").map(String.init), let day = picks.first.flatMap(iso.date) {
            Store.clock = { day.addingTimeInterval(elapsed) }
            for id in picks.dropFirst().compactMap(SceneID.init) {
                Settings.shared.pick(id)
                for _ in 0..<Int(20 * fps) { step() }
                print("picked \(id.rawValue) → sceneMode \(Settings.shared.sceneMode), showing \(world.scene.rawValue)")
            }
            elapsed = 0
            Store.clock = { filmStart.addingTimeInterval(elapsed) }
        }
        // Warm up: let the piles settle and the cast arrive.
        let warm = Double(ProcessInfo.processInfo.environment["CHUXUE_FILM_WARM"] ?? "45") ?? 45
        for _ in 0..<Int(warm * fps) { step() }

        let ffmpeg = Process()
        ffmpeg.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FFMPEG"] ?? "/opt/homebrew/bin/ffmpeg")
        ffmpeg.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(pw)x\(ph)", "-r", "60", "-i", "-",
                            "-c:v", "libx264", "-preset", "slow", "-crf", "12", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                            "\(dir)/film.mp4"]
        let pipe = Pipe()
        ffmpeg.standardInput = pipe
        do { try ffmpeg.run() } catch { fail("ffmpeg: \(error)") }
        let sink = pipe.fileHandleForWriting

        func render(still: String? = nil) {
            // desktop under the overlay
            NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
            wallpaper.draw(in: NSRect(x: 0, y: 0, width: W, height: H), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
            if let notesImg { drawWindow(notesImg, notes) }
            if let termImg, lone == nil { drawWindow(termImg, term) }
            dockImg.draw(in: NSRect(x: 0, y: 0, width: W, height: H), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            ctx.flush()
            tex.replace(region: region, mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: pw * 4)

            let rpd = MTLRenderPassDescriptor()
            rpd.colorAttachments[0].texture = tex
            rpd.colorAttachments[0].loadAction = .load
            rpd.colorAttachments[0].storeAction = .store
            let cb = r.queue.makeCommandBuffer()!
            let enc = cb.makeRenderCommandEncoder(descriptor: rpd)!
            r.encode(world, into: enc, arena: arena, rect: screen, scale: Float(S))
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            tex.getBytes(ctx.data!, bytesPerRow: pw * 4, from: region, mipmapLevel: 0)

            // the menu bar and the pointer sit above the overlay
            if !bare { menuImg.draw(in: NSRect(x: 0, y: 0, width: W, height: menuBar), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
            let arrow = NSCursor.arrow
            let a = arrow.image
            // The scene pictures in the panel show the scene, not a pointer.
            if !bare { a.draw(in: NSRect(x: CGFloat(cur.x) - arrow.hotSpot.x, y: CGFloat(cur.y) - arrow.hotSpot.y, width: a.size.width, height: a.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
            ctx.flush()
            sink.write(Data(bytesNoCopy: ctx.data!, count: pw * ph * 4, deallocator: .none))
            if let still, let img = ctx.makeImage() {
                let rep = NSBitmapImageRep(cgImage: img)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(still).png"))
            }
        }

        func drawWindow(_ img: NSImage, _ rect: CGRect) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 46, color: CGColor(gray: 0, alpha: 0.55))
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            ctx.restoreGState()
        }

        // Timeline helpers. Each segment runs for `dur` seconds and gets eased progress.
        var clock = 0.0
        func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
        func hold(_ dur: Double, stills: [Double: String] = [:]) {
            let n = Int(dur * fps)
            for i in 0..<n {
                step()
                let s = stills.first { Int($0.key * fps) == i }?.value
                render(still: s)
            }
            clock += dur
        }
        func move(to target: @escaping () -> V2, _ dur: Double, arc: Float = 0, during: ((Double) -> Void)? = nil) {
            let from = cur
            let n = max(Int(dur * fps), 1)
            for i in 1...n {
                let k = Float(ease(Double(i) / Double(n)))
                let to = target()
                cur = from + (to - from) * k + V2(0, -arc * 4 * k * (1 - k))
                during?(Double(k))
                step()
                render()
            }
            clock += dur
        }
        func snowman(nearX x: Float, onStage: Bool = true) -> Snowman? {
            world.cast.men.filter { $0.standing && (!onStage || $0.surf === world.stage) }
                .min { abs($0.x - x) < abs($1.x - x) }
        }

        func follow(_ target: @escaping () -> V2, _ dur: Double) {
            for _ in 0..<max(Int(dur * fps), 1) { cur = target(); step(); render() }
            clock += dur
        }

        if world.scene != .snow || ProcessInfo.processInfo.environment["CHUXUE_FILM_IDLE"] != nil {
            // A scene preview: the pointer stays away, stills every two seconds.
            let secs = Double(ProcessInfo.processInfo.environment["CHUXUE_FILM_SECONDS"] ?? "16") ?? 16
            var stills: [Double: String] = [:]
            var k = 2.0
            while k < secs { stills[k] = String(format: "%@_%02d", world.scene.rawValue, Int(k)); k += 2 }
            if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .lunarNewYear {
                // 采青: dangle the green above a lion, then a few strings of firecrackers.
                hold(2)
                let lion = world.cast.men.filter { $0.standing }.min { abs($0.x - 640) < abs($1.x - 640) }
                let lx = lion?.x ?? 640
                let inward: Float = lx < 640 ? 1 : -1
                move(to: { V2(lx + inward * 110, 560) }, 1.2, arc: 20)
                option = true
                hold(2, stills: [1.5: "qing_a"])
                move(to: { V2(lx + inward * 70, 615) }, 1.0, arc: 8)
                hold(7, stills: [1: "qing_b", 2: "qing_c", 3: "qing_d", 4.5: "qing_e", 6: "qing_f"])
                option = false
                hold(1)
                option = true
                hold(0.3)
                for q in [V2(360, 520), V2(700, 470), V2(1000, 540)] {
                    move(to: { q }, 0.5, arc: 10)
                    world.userClick(at: q)
                    hold(0.5)
                }
                option = false
                move(to: { V2(1180, 380) }, 0.8, arc: 10)
                hold(5, stills: [0.6: "pop_a", 4.5: "pop_b"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .countdown {
                // Picked by hand, it rehearses midnight: lights rise, count down, become the year, and fall as gold.
                hold(34, stills: [2.5: "cd_a", 5: "cd_b", 8.2: "cd_c", 12.2: "cd_d", 14.8: "cd_e", 16: "cd_f", 18.6: "cd_g", 20: "cd_h", 23: "cd_i", 27: "cd_j", 31: "cd_k"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .qixi {
                // Night falls on the Milky Way; a wish hung on the bamboo; the magpies called up to make the bridge.
                hold(9, stills: [3: "qx_a", 8.5: "qx_b"])
                let st = world.stage
                let bx = (st?.x1 ?? 1100) - 34, by = (st?.y ?? 720) - 110
                move(to: { V2(bx - 6, by) }, 1.0, arc: 20)
                option = true
                hold(0.2)
                world.userClick(at: V2(bx - 6, by))
                option = false
                hold(2.5, stills: [0.3: "wish_a", 2.2: "wish_b"])
                move(to: { V2(640, 420) }, 0.9, arc: 20)
                option = true
                hold(14, stills: [1.2: "br_a", 2.5: "br_b", 4: "br_c", 6: "br_d", 8: "br_e", 10: "br_f", 13: "br_g"])
                option = false
                hold(4, stills: [1.5: "br_h", 3.8: "br_i"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .autumn {
                // Leaves; acorns dropped for the squirrels; the rake gathers a heap; somebody dives in.
                hold(4, stills: [1.5: "au_a", 3.8: "au_b"])
                let dy = world.stage?.y ?? 720
                move(to: { V2(560, dy - 90) }, 0.9, arc: 20)
                option = true
                hold(0.2)
                world.userClick(at: V2(560, dy - 90))
                option = false
                move(to: { V2(900, 420) }, 0.8, arc: 10)
                hold(8, stills: [0.6: "ac_a", 1.6: "ac_b", 3: "ac_c", 5: "ac_d", 7.5: "ac_e"])
                move(to: { V2(300, dy - 3) }, 1.0, arc: 30)
                option = true
                hold(0.3)
                move(to: { V2(470, dy - 3) }, 1.6)
                hold(0.05, stills: [0: "rake_a"])
                move(to: { V2(640, dy - 3) }, 1.6)
                hold(0.4, stills: [0.2: "rake_b"])
                option = false
                move(to: { V2(760, 380) }, 0.8, arc: 10)
                hold(8, stills: [0.8: "dive_a", 1.6: "dive_b", 2.2: "dive_c", 2.6: "dive_d", 3.2: "dive_e", 5: "dive_f"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .rain {
                // Rain; the pointer rests over a frog; an umbrella held over the Dock; fireflies let go.
                hold(5, stills: [2: "rain_a", 4.5: "rain_b"])
                let f = world.cast.men.filter { $0.standing }.min { abs($0.x - 640) < abs($1.x - 640) }
                let fx = f?.x ?? 640, fy = f?.headCenter.y ?? 690
                move(to: { V2(fx + 18, fy - 40) }, 1.2, arc: 20)
                hold(2.2, stills: [1.05: "tongue_a", 1.12: "tongue_b", 1.6: "tongue_c"])
                move(to: { V2(fx + 30, 620) }, 0.8, arc: 10)
                option = true
                hold(5, stills: [1.5: "umb_a", 4.5: "umb_b"])
                option = false
                hold(0.5)
                option = true
                hold(0.2)
                world.userClick(at: V2(fx - 20, 600))
                option = false
                move(to: { V2(1100, 300) }, 0.8, arc: 10)
                hold(6, stills: [1.5: "ff_a", 4: "ff_b", 5.8: "ff_c"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .sakura {
                // Petals; a sprig held out for a white-eye; a handful of petals thrown.
                hold(5, stills: [2: "sak_a", 4.5: "sak_b"])
                move(to: { V2(560, 520) }, 1.2, arc: 20)
                option = true
                hold(4, stills: [1.5: "sprig_a", 3.5: "sprig_b"])
                move(to: { V2(620, 500) }, 2.5, arc: 10)
                hold(2, stills: [1: "sprig_c"])
                option = false
                hold(0.6)
                option = true
                hold(0.2)
                world.userClick(at: V2(760, 430))
                option = false
                move(to: { V2(900, 300) }, 0.8, arc: 10)
                hold(4, stills: [0.4: "toss_a", 1.5: "toss_b", 3.5: "toss_c"])
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil && world.scene == .midAutumn {
                // The moon up, someone pounding mochi; a mooncake dropped by a rabbit; then the lantern walked along the Dock.
                hold(8, stills: [3: "moon_a", 7.5: "moon_b"])
                let r = world.cast.men.filter { $0.standing && $0.act != .pound }.min { abs($0.x - 640) < abs($1.x - 640) }
                let rx = (r?.x ?? 640) + 46
                move(to: { V2(rx, 590) }, 1.0, arc: 20)
                option = true
                hold(0.2)
                world.userClick(at: V2(rx, 590))
                option = false
                move(to: { V2(rx + 160, 420) }, 0.8, arc: 10)
                hold(7, stills: [1.5: "cake_a", 3: "cake_b", 4.5: "cake_c", 6.2: "cake_d"])
                move(to: { V2(330, 600) }, 1.0, arc: 20)
                option = true
                hold(1)
                move(to: { V2(900, 600) }, 6.0, arc: 12)
                hold(2.5, stills: [0.5: "lan_a", 2.2: "lan_b"])
                option = false
                hold(2)
            } else if ProcessInfo.processInfo.environment["CHUXUE_FILM_PLAY"] != nil {
                if ProcessInfo.processInfo.environment["CHUXUE_FW_SENKO"] != nil {
                    // One sparkler all the way down, carried gently across the sky halfway through.
                    hold(1)
                    move(to: { V2(700, 300) }, 1.0, arc: 20)
                    option = true
                    hold(9, stills: [8: "long_08"])
                    move(to: { V2(900, 260) }, 1.2, arc: 30)
                    hold(15, stills: [0.5: "long_moved", 11: "long_21", 12.4: "long_done", 13.4: "long_out"])
                    option = false
                    hold(1)
                    sink.closeFile(); ffmpeg.waitUntilExit(); exit(0)
                }
                // The hand: a sparkler held steady, then shaken loose; two taps; a full charge.
                hold(2)
                move(to: { V2(820, 300) }, 1.2, arc: 30)
                option = true
                hold(6, stills: [1.5: "sk1", 2: "senko_a", 3: "sk3", 4: "sk4", 5: "senko_b"])
                move(to: { V2(1020, 260) }, 0.12)
                move(to: { V2(860, 330) }, 0.12)
                hold(1.2, stills: [0.3: "senko_shake"])
                for q in [V2(300, 200), V2(980, 180)] {
                    move(to: { q }, 0.5, arc: 10)
                    down = true; hold(0.08); down = false
                    hold(0.5)
                }
                move(to: { V2(560, 250) }, 0.8, arc: 10)
                down = true
                hold(2.6, stills: [0.8: "charge_a", 2.4: "charge_b"])
                down = false
                hold(6.5, stills: [1.2: "shaku_rise", 2.55: "shaku_a", 3.2: "shaku_b", 4.4: "shaku_c"])
                option = false
                hold(2)
            } else {
                hold(secs, stills: stills)
            }
            sink.closeFile()
            ffmpeg.waitUntilExit()
            print("\(dir)/film.mp4  \(String(format: "%.1f", clock)) s")
            exit(0)
        }

        // 0 — snow on a quiet desk, then the pointer comes in over a snowman on the Dock
        hold(1.2)
        guard let first = snowman(nearX: Float(platter.minX + platter.width * 0.3)) else { fail("no snowman on the Dock") }
        move(to: { first.headCenter + V2(1, -1) }, 1.4)
        follow({ first.headCenter + V2(1, -1) }, 0.6)
        // 1 — pick it up and set it down on the terminal's title bar
        down = true
        if !world.cast.grab(at: cur) && !world.cast.grab(at: first.bodyCenter) { fail("grab missed \(first.id) at \(cur)") }
        move(to: { V2(Float(term.minX) + 72, Float(term.minY) - 56) }, 1.3, arc: 50)
        move(to: { V2(Float(term.minX) + 74, Float(term.minY) - 50) }, 0.25)
        down = false
        world.cast.release()
        // 2 — take the window by its title bar and walk it across the desk; the snow and the snowman ride along
        move(to: { V2(Float(term.minX) + 130, Float(term.minY) + 13) }, 0.9)
        hold(0.3)
        down = true
        let start = term.origin
        move(to: { V2(Float(term.minX) + 130, Float(term.minY) + 13) }, 1.5) { k in
            term.origin = CGPoint(x: start.x + 170 * k, y: start.y - 30 * k)
            stage()
        }
        // 3 — a flick: the pile and its passenger come off
        var base = term.origin
        let rider = first.x - Float(term.minX) < Float(term.maxX) - first.x ? CGFloat(-1) : 1
        log("rider \(first.id) x=\(Int(first.x)) act=\(first.act) window \(Int(term.minX))…\(Int(term.maxX)) flick \(rider)")
        for f: (dx: CGFloat, dur: Double) in [(140 * rider, 0.1), (-140 * rider, 0.12), (0, 0.35)] {
            let from = base
            move(to: { V2(Float(term.minX) + 130, Float(term.minY) + 13) }, f.dur) { k in
                term.origin = CGPoint(x: from.x + f.dx * k, y: from.y)
                stage()
            }
            base = term.origin
        }
        down = false
        hold(1.0)
        // 4 — hold ⌥ and throw one at a snowman on the Dock; it answers at the glass
        guard let target = snowman(nearX: Float(platter.maxX - platter.width * 0.22)) else { fail("no target") }
        for m in world.cast.men { log("man \(m.id) x=\(Int(m.x)) y=\(Int(m.y)) act=\(m.act) onStage=\(m.surf === world.stage)") }
        move(to: { target.headCenter + V2(0, 4) }, 1.2)
        option = true
        follow({ target.headCenter + V2(0, 4) }, 0.25)
        world.cast.userThrow(at: cur)
        follow({ target.headCenter + V2(0, 4) }, 0.25)
        option = false
        move(to: { V2(Float(W) * 0.64, Float(H) * 0.32) }, 1.4)
        hold(6.5, stills: [4.2: "still_splat"])

        sink.closeFile()
        ffmpeg.waitUntilExit()
        print("\(dir)/film.mp4  \(String(format: "%.1f", clock)) s")
        exit(0)
    }

    private static func renderDock(apps: [String], running: Set<Int>, platter: CGRect, tile: CGFloat, pitch: CGFloat, sep: CGFloat,
                                   wallpaper: NSImage) -> NSImage {
        NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
            let g = NSGraphicsContext.current!.cgContext
            let radius = platter.height * 0.36
            let path = CGPath(roundedRect: platter, cornerWidth: radius, cornerHeight: radius, transform: nil)
            // shadow, then frosted glass over a blurred copy of what is behind it
            g.saveGState()
            g.setShadow(offset: CGSize(width: 0, height: 8), blur: 26, color: CGColor(gray: 0, alpha: 0.32))
            g.addPath(path); g.setFillColor(CGColor(gray: 0, alpha: 0.2)); g.fillPath()
            g.restoreGState()
            g.saveGState()
            g.addPath(path); g.clip()
            if let cg = wallpaper.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let ci = CIImage(cgImage: cg).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 36])
                    .cropped(to: CIImage(cgImage: cg).extent)
                if let blurred = CIContext().createCGImage(ci, from: CIImage(cgImage: cg).extent) {
                    NSImage(cgImage: blurred, size: NSSize(width: W, height: H)).draw(in: NSRect(x: 0, y: 0, width: W, height: H))
                }
            }
            g.setFillColor(CGColor(srgbRed: 0.85, green: 0.9, blue: 1, alpha: 0.2)); g.fill(platter)
            g.restoreGState()
            g.addPath(path); g.setStrokeColor(CGColor(gray: 1, alpha: 0.28)); g.setLineWidth(1); g.strokePath()
            let inner = CGPath(roundedRect: platter.insetBy(dx: 1, dy: 1), cornerWidth: radius - 1, cornerHeight: radius - 1, transform: nil)
            g.saveGState()
            g.addPath(inner); g.clip()
            g.setStrokeColor(CGColor(gray: 1, alpha: 0.35)); g.setLineWidth(1)
            g.move(to: CGPoint(x: platter.minX + radius, y: platter.minY + 1.5)); g.addLine(to: CGPoint(x: platter.maxX - radius, y: platter.minY + 1.5)); g.strokePath()
            g.restoreGState()

            var x = platter.minX + 2.5
            let iy = platter.midY - tile / 2 - 1
            func icon(_ img: NSImage, dot: Bool) {
                img.draw(in: NSRect(x: x + (pitch - tile) / 2, y: iy, width: tile, height: tile))
                if dot {
                    g.setFillColor(CGColor(gray: 1, alpha: 0.8))
                    g.fillEllipse(in: CGRect(x: x + pitch / 2 - 1.6, y: platter.maxY - 5.5, width: 3.2, height: 3.2))
                }
                x += pitch
            }
            for (i, id) in apps.enumerated() {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
                icon(NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path), dot: running.contains(i))
            }
            g.setStrokeColor(CGColor(gray: 1, alpha: 0.3)); g.setLineWidth(1)
            g.move(to: CGPoint(x: x + sep / 2, y: platter.minY + 10)); g.addLine(to: CGPoint(x: x + sep / 2, y: platter.maxY - 10)); g.strokePath()
            x += sep
            let trash = NSImage(named: NSImage.trashEmptyName) ?? NSWorkspace.shared.icon(for: .folder)
            icon(trash, dot: false)
            return true
        }
    }

    private static func renderMenuBar(height: CGFloat, struck: Bool = false) -> NSImage {
        NSImage(size: NSSize(width: W, height: height), flipped: true) { _ in
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0, alpha: 0.35); shadow.shadowBlurRadius = 3; shadow.shadowOffset = NSSize(width: 0, height: -0.5)
            func text(_ s: String, _ x: CGFloat, bold: Bool = false) -> CGFloat {
                let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: bold ? .bold : .medium),
                                                        .foregroundColor: NSColor.white, .shadow: shadow]
                let str = NSAttributedString(string: s, attributes: a)
                str.draw(at: NSPoint(x: x, y: (height - str.size().height) / 2))
                return str.size().width
            }
            func symbol(_ name: String, _ x: CGFloat, size: CGFloat = 13) -> CGFloat {
                let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [.white]))
                guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return 0 }
                img.draw(in: NSRect(x: x, y: (height - img.size.height) / 2, width: img.size.width, height: img.size.height))
                return img.size.width
            }
            var x: CGFloat = 20
            x += symbol("applelogo", x, size: 14) + 20
            x += text(zh ? "备忘录" : "Notes", x, bold: true) + 20
            for item in zh ? ["文件", "编辑", "格式", "显示", "窗口", "帮助"] : ["File", "Edit", "Format", "View", "Window", "Help"] { x += text(item, x) + 20 }

            var r = W - 16
            let stamp = Film.stamp(for: Settings.shared.targetScene, struck: struck)
            let clock = NSAttributedString(string: stamp, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)])
            r -= clock.size().width; _ = text(stamp, r)
            r -= 34; _ = symbol("switch.2", r)
            r -= 32; _ = symbol("magnifyingglass", r)
            r -= 34; _ = symbol("wifi", r)
            r -= 40; _ = symbol("battery.75percent", r, size: 12)
            r -= 32
            let flake = MenuIcon.make()
            flake.isTemplate = false
            let tinted = NSImage(size: flake.size, flipped: false) { rect in
                flake.draw(in: rect)
                NSColor.white.set(); rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: r, y: (height - 18) / 2, width: 18, height: 18))
            return true
        }
    }

    private static func log(_ msg: String) {
        FileHandle.standardError.write("film: \(msg)\n".data(using: .utf8)!)
    }

    private static func fail(_ msg: String) -> Never {
        FileHandle.standardError.write("film: \(msg)\n".data(using: .utf8)!)
        exit(1)
    }

    /// The menu bar clock for a scene: an evening on which the calendar would pick it.
    static func stamp(for scene: SceneID, struck: Bool = false) -> String {
        var g = Calendar(identifier: .gregorian); g.timeZone = .current
        func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date { g.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))! }
        func lunar(_ lm: Int, _ ld: Int, _ h: Int, _ mi: Int) -> Date {
            var c = Calendar(identifier: .chinese); c.timeZone = .current
            var d = day(2027, 1, 1, h, mi)
            for _ in 0..<366 {
                let l = c.dateComponents([.month, .day, .isLeapMonth], from: d)
                if l.month == lm && l.day == ld && l.isLeapMonth != true { return d }
                d = g.date(byAdding: .day, value: 1, to: d)!
            }
            return d
        }
        let date: Date
        switch scene {
        case .snow: date = day(2026, 12, 24, 21, 41)
        case .countdown: date = struck ? day(2027, 1, 1, 0, 0) : day(2026, 12, 31, 23, 59)
        // sky lanterns only rise around the Lantern Festival
        case .lunarNewYear: date = lunar(1, ProcessInfo.processInfo.environment["CHUXUE_LANTERN"] != nil ? 15 : 1, 20, 8)
        case .sakura: date = day(2027, 4, 3, 14, 20)
        case .rain: date = day(2027, 6, 18, 16, 5)
        case .qixi: date = lunar(7, 7, 21, 30)
        case .fireworks: date = day(2027, 8, 1, 20, 15)
        case .midAutumn: date = lunar(8, 15, 21, 10)
        case .autumn: date = day(2027, 11, 12, 17, 30)
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: zh ? "zh_CN" : "en_GB")
        f.dateFormat = zh ? "M月d日 EEE  HH:mm" : "EEE d MMM  HH:mm"
        return f.string(from: date)
    }
}
