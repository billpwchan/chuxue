import AVFoundation
import os

/// A synthesized comb-and-cylinder music box playing public-domain carols.
/// Tines: a strong fundamental with a detuned twin, then the cantilever's inharmonic
/// partials (~5.9x, ~11.4x) that give the bright, quickly-fading ping.
final class MusicBox {
    struct Song {
        let names: (String, String, String)
        var name: String { L(names.0, names.1, names.2) }
        let bpm: Double; let beats: Double; let melody: String; let chords: [String]; let pattern: [(Double, Int, Float)] }

    static let songs: [Song] = [
        Song(names: ("铃儿响叮当", "鈴兒響叮噹", "Jingle Bells"), bpm: 116, beats: 4,
             melody: """
             D5:1 B5:1 A5:1 G5:1 | D5:3 D5:0.5 D5:0.5 | D5:1 B5:1 A5:1 G5:1 | E5:4 | E5:1 C6:1 B5:1 A5:1 | F#5:4 | D6:1 D6:1 C6:1 A5:1 | B5:4 |
             D5:1 B5:1 A5:1 G5:1 | D5:4 | D5:1 B5:1 A5:1 G5:1 | E5:3 E5:1 | E5:1 C6:1 B5:1 A5:1 | D6:1 D6:1 D6:1 D6:1 | E6:1 D6:1 C6:1 A5:1 | G5:4 |
             B5:1 B5:1 B5:2 | B5:1 B5:1 B5:2 | B5:1 D6:1 G5:1.5 A5:0.5 | B5:4 | C6:1 C6:1 C6:1.5 C6:0.5 | C6:1 B5:1 B5:1 B5:0.5 B5:0.5 | B5:1 A5:1 A5:1 B5:1 | A5:2 D6:2 |
             B5:1 B5:1 B5:2 | B5:1 B5:1 B5:2 | B5:1 D6:1 G5:1.5 A5:0.5 | B5:4 | C6:1 C6:1 C6:1.5 C6:0.5 | C6:1 B5:1 B5:1 B5:0.5 B5:0.5 | D6:1 D6:1 C6:1 A5:1 | G5:4
             """,
             chords: ["G", "G", "G", "C", "C", "D", "D7", "G", "G", "G", "G", "C", "C", "D", "D7", "G",
                      "G", "G", "G", "G", "C", "G", "A7", "D7", "G", "G", "G", "G", "C", "G", "D7", "G"],
             pattern: [(0, 0, 0.42), (1, 2, 0.2), (2, 1, 0.22), (3, 2, 0.2)]),
        Song(names: ("祝你圣诞快乐", "祝你聖誕快樂", "We Wish You a Merry Christmas"), bpm: 104, beats: 3,
             melody: """
             D5:1 | G5:1 G5:0.5 A5:0.5 G5:0.5 F#5:0.5 | E5:1 E5:1 E5:1 | A5:1 A5:0.5 B5:0.5 A5:0.5 G5:0.5 | F#5:1 D5:1 D5:1 | B5:1 B5:0.5 C6:0.5 B5:0.5 A5:0.5 | G5:1 E5:1 D5:0.5 D5:0.5 | E5:1 A5:1 F#5:1 | G5:2 D5:1 |
             G5:1 G5:1 G5:1 | F#5:2 F#5:1 | G5:1 F#5:1 E5:1 | D5:2 A5:1 | B5:1 A5:1 G5:1 | D6:1 D5:1 D5:0.5 D5:0.5 | E5:1 A5:1 F#5:1 | G5:2 D5:1 |
             G5:1 G5:0.5 A5:0.5 G5:0.5 F#5:0.5 | E5:1 E5:1 E5:1 | A5:1 A5:0.5 B5:0.5 A5:0.5 G5:0.5 | F#5:1 D5:1 D5:1 | B5:1 B5:0.5 C6:0.5 B5:0.5 A5:0.5 | G5:1 E5:1 D5:0.5 D5:0.5 | E5:1 A5:1 F#5:1 | G5:3
             """,
             chords: ["-", "G", "C", "A7", "D", "B7", "Em", "D7", "G",
                      "G", "D", "C", "D", "G", "D", "D7", "G",
                      "G", "C", "A7", "D", "B7", "Em", "D7", "G"],
             pattern: [(0, 0, 0.4), (1, 2, 0.2), (2, 1, 0.2)]),
        Song(names: ("平安夜", "平安夜", "Silent Night"), bpm: 76, beats: 3,
             melody: """
             G5:1.5 A5:0.5 G5:1 | E5:3 | G5:1.5 A5:0.5 G5:1 | E5:3 | D6:2 D6:1 | B5:3 | C6:2 C6:1 | G5:3 |
             A5:2 A5:1 | C6:1.5 B5:0.5 A5:1 | G5:1.5 A5:0.5 G5:1 | E5:3 | A5:2 A5:1 | C6:1.5 B5:0.5 A5:1 | G5:1.5 A5:0.5 G5:1 | E5:3 |
             D6:2 D6:1 | F6:1.5 D6:0.5 B5:1 | C6:3 | E6:3 | C6:1.5 G5:0.5 E5:1 | G5:1.5 F5:0.5 D5:1 | C5:3 | R:3
             """,
             chords: ["C", "C", "C", "C", "G", "G", "C", "C", "F", "F", "C", "C", "F", "F", "C", "C",
                      "G", "G7", "C", "C", "C", "G7", "C", "C"],
             pattern: [(0, 0, 0.4), (0.5, 2, 0.16), (1, 1, 0.17), (1.5, 3, 0.19), (2, 1, 0.15), (2.5, 2, 0.14)]),
        Song(names: ("装饰大厅", "裝飾大廳", "Deck the Halls"), bpm: 118, beats: 4,
             melody: """
             G5:1.5 F5:0.5 E5:1 D5:1 | C5:1 D5:1 E5:1 C5:1 | D5:0.5 E5:0.5 F5:0.5 D5:0.5 E5:1.5 D5:0.5 | C5:1 B4:1 C5:2 |
             G5:1.5 F5:0.5 E5:1 D5:1 | C5:1 D5:1 E5:1 C5:1 | D5:0.5 E5:0.5 F5:0.5 D5:0.5 E5:1.5 D5:0.5 | C5:1 B4:1 C5:2 |
             D5:1.5 E5:0.5 F5:1 D5:1 | E5:1.5 F5:0.5 G5:1 D5:1 | E5:0.5 F#5:0.5 G5:1 A5:0.5 B5:0.5 C6:1 | B5:1 A5:1 G5:2 |
             G5:1.5 F5:0.5 E5:1 D5:1 | C5:1 D5:1 E5:1 C5:1 | A5:0.5 A5:0.5 A5:0.5 A5:0.5 G5:1.5 F5:0.5 | E5:1 D5:1 C5:2
             """,
             chords: ["C", "C", "G7", "C", "C", "C", "G7", "C", "G", "C", "D7", "G", "C", "C", "F", "C"],
             pattern: [(0, 0, 0.42), (1, 2, 0.2), (2, 1, 0.2), (3, 2, 0.18)]),
    ]

    private struct Event { let frame: Int; let freq: Float; let vel: Float }

    private final class Synth {
        var lock = os_unfair_lock()
        var events: [Event] = []
        var next = 0
        var frame = 0
        var endFrame = 0
        var gain: Float = 0
        var targetGain: Float = 0
        var volume: Float = 0.55
        var finished = false
        // Voices: up to 24, 5 partials each, flattened. Raw buffers, so the audio thread pays no
        // exclusivity or copy-on-write checks per sample; as Swift arrays they cost ~15% of a core.
        static let P = 5
        let phase = Synth.buffer(Float(0), 24 * 5)
        let inc = Synth.buffer(Float(0), 24 * 5)
        let amp = Synth.buffer(Float(0), 24 * 5)
        let dec = Synth.buffer(Float(0), 24 * 5)
        let age = Synth.buffer(0, 24)
        let live = Synth.buffer(false, 24)
        let table = Synth.buffer(Float(0), 4097)
        init() { for i in 0...4096 { table[i] = sin(Float(i) / 4096 * 2 * .pi) } }
        deinit { for p in [phase, inc, amp, dec, table] { p.deallocate() }; age.deallocate(); live.deallocate() }

        static func buffer<T>(_ value: T, _ count: Int) -> UnsafeMutablePointer<T> {
            let p = UnsafeMutablePointer<T>.allocate(capacity: count)
            p.initialize(repeating: value, count: count)
            return p
        }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var node: AVAudioSourceNode!
    private let synth = Synth()
    private let sr: Double
    private var watch: Timer?
    private(set) var playing = false
    var onTrackChange: ((Int) -> Void)?
    private var current = 0

    init() {
        sr = engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? engine.outputNode.outputFormat(forBus: 0).sampleRate : 48000
        let s = synth
        let srF = Float(sr)
        node = AVAudioSourceNode { _, _, frameCount, abl -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(abl)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let n = Int(frameCount)
            if !os_unfair_lock_trylock(&s.lock) {
                for i in 0..<n { out[i] = 0 }
                for b in buffers.dropFirst() { memcpy(b.mData, out, n * 4) }
                return noErr
            }
            let phase = s.phase, inc = s.inc, amp = s.amp, dec = s.dec, age = s.age, live = s.live, table = s.table
            let events = s.events, targetGain = s.targetGain, volume = s.volume
            var next = s.next, frame = s.frame, gain = s.gain
            for i in 0..<n {
                while next < events.count && events[next].frame <= frame {
                    let e = events[next]; next += 1
                    MusicBox.strike(s, freq: e.freq, vel: e.vel, sr: srF)
                }
                var acc: Float = 0
                for v in 0..<24 where live[v] {
                    let base = v * Synth.P
                    var sum: Float = 0
                    for k in 0..<Synth.P {
                        let ph = phase[base + k]
                        let idx = Int(ph * 4096)
                        let f = ph * 4096 - Float(idx)
                        sum += (table[idx] + (table[idx + 1] - table[idx]) * f) * amp[base + k]
                        var np = ph + inc[base + k]
                        if np >= 1 { np -= 1 }
                        phase[base + k] = np
                        amp[base + k] *= dec[base + k]
                    }
                    let att = min(Float(age[v]) / (srF * 0.0018), 1)
                    age[v] += 1
                    acc += sum * att
                    if amp[base] < 0.0002 { live[v] = false }
                }
                gain += (targetGain - gain) * 0.0004
                out[i] = tanh(acc * 0.22 * gain * volume)
                frame += 1
            }
            s.next = next; s.frame = frame; s.gain = gain
            if next >= events.count && frame > s.endFrame { s.finished = true }
            os_unfair_lock_unlock(&s.lock)
            for b in buffers.dropFirst() { memcpy(b.mData, out, n * 4) }
            return noErr
        }
        let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        engine.attach(node)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.mediumHall)
        reverb.wetDryMix = 28
        engine.connect(node, to: reverb, format: mono)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
    }

    private static func strike(_ s: Synth, freq: Float, vel: Float, sr: Float) {
        var v = 0
        if let free = (0..<24).first(where: { !s.live[$0] }) { v = free } else {
            var oldest = 0
            for i in 0..<24 where s.age[i] > s.age[oldest] { oldest = i }
            v = oldest
        }
        let ratios: [Float] = [1, 1.0017, 2.0, 5.93, 11.4]
        let amps: [Float] = [1, 0.3, 0.08, 0.2 * (1 + (freq > 1000 ? -0.3 : 0)), 0.05]
        let t1 = 1.9 * pow(523 / freq, 0.45)
        let taus: [Float] = [t1, t1 * 0.9, t1 * 0.4, 0.2, 0.06]
        for k in 0..<Synth.P {
            let f = freq * ratios[k]
            let i = v * Synth.P + k
            s.inc[i] = f < sr * 0.45 ? f / sr : 0
            s.amp[i] = f < sr * 0.45 ? amps[k] * vel : 0
            s.dec[i] = exp(-1 / (taus[k] * sr))
            s.phase[i] = k == 1 ? 0.25 : 0
        }
        s.age[v] = 0
        s.live[v] = true
    }

    static func midi(_ name: Substring) -> Int? {
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var it = name.makeIterator()
        guard let l = it.next(), var pc = letters[l] else { return nil }
        var rest = String(name.dropFirst())
        if rest.hasPrefix("#") { pc += 1; rest.removeFirst() } else if rest.hasPrefix("b") { pc -= 1; rest.removeFirst() }
        guard let oct = Int(rest) else { return nil }
        return 12 * (oct + 1) + pc
    }

    private static func chordTones(_ c: String) -> [Int]? {
        guard c != "-", let first = c.first else { return nil }
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard var root = letters[first] else { return nil }
        var q = c.dropFirst()
        if q.hasPrefix("#") { root += 1; q = q.dropFirst() }
        let minor = q.hasPrefix("m")
        let seventh = q.hasSuffix("7")
        var bass = 48 + root
        if bass < 52 { bass += 12 }
        let third = bass + 12 + (minor ? 3 : 4)
        let fifth = bass + 12 + 7
        return [bass, third, seventh ? bass + 12 + 10 : fifth, bass + 12]
    }

    private func compile(_ song: Song) -> (events: [Event], end: Int) {
        var events: [Event] = []
        let spb = 60.0 / song.bpm
        var t = 0.0
        var bar = 0
        var barStart = 0.0
        let bars = song.melody.split(separator: "|")
        let totalBars = bars.count
        func stretch(_ bar: Int) -> Double { bar >= totalBars - 2 ? 1.0 + Double(bar - (totalBars - 3)) * 0.14 : 1.0 }
        for b in bars {
            barStart = t
            var beat = 0.0
            let k = stretch(bar)
            for tok in b.split(whereSeparator: { $0 == " " || $0 == "\n" }) where !tok.isEmpty {
                let parts = tok.split(separator: ":")
                guard parts.count == 2, let dur = Double(parts[1]) else { continue }
                if parts[0] != "R", let m = MusicBox.midi(parts[0]) {
                    let jitter = Double.random(in: -0.006...0.006)
                    let accent: Float = beat.truncatingRemainder(dividingBy: song.beats) == 0 ? 1.0 : 0.86
                    events.append(Event(frame: Int((t + jitter) * sr), freq: 440 * pow(2, Float(m - 69) / 12), vel: accent * Float.random(in: 0.88...1.0)))
                }
                t += dur * spb * k
                beat += dur
            }
            let barBeats = beat
            if bar < song.chords.count, let tones = MusicBox.chordTones(song.chords[bar]) {
                for (off, idx, vel) in song.pattern where off < barBeats - 0.01 {
                    let m = tones[min(idx, tones.count - 1)]
                    events.append(Event(frame: Int((barStart + off * spb * k) * sr), freq: 440 * pow(2, Float(m - 69) / 12), vel: vel * Float.random(in: 0.9...1.0)))
                }
            }
            bar += 1
        }
        events.sort { $0.frame < $1.frame }
        return (events, Int((t + 3.0) * sr))
    }

    func play(track: Int) {
        current = (track % MusicBox.songs.count + MusicBox.songs.count) % MusicBox.songs.count
        let (ev, end) = compile(MusicBox.songs[current])
        os_unfair_lock_lock(&synth.lock)
        let start = synth.frame + Int(0.25 * sr)
        synth.events = ev.map { Event(frame: $0.frame + start, freq: $0.freq, vel: $0.vel) }
        synth.next = 0
        synth.endFrame = end + start
        synth.finished = false
        synth.targetGain = 1
        os_unfair_lock_unlock(&synth.lock)
        if !engine.isRunning { try? engine.start() }
        playing = true
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.checkEnd() }
    }

    private func checkEnd() {
        guard playing else { return }
        os_unfair_lock_lock(&synth.lock)
        let done = synth.finished
        os_unfair_lock_unlock(&synth.lock)
        if done {
            let next = (current + 1) % MusicBox.songs.count
            play(track: next)
            onTrackChange?(next)
        }
    }

    func setVolume(_ v: Double) {
        os_unfair_lock_lock(&synth.lock)
        synth.volume = Float(v)
        os_unfair_lock_unlock(&synth.lock)
    }

    func stop() {
        playing = false
        watch?.invalidate(); watch = nil
        os_unfair_lock_lock(&synth.lock)
        synth.targetGain = 0
        synth.events = []
        synth.next = 0
        os_unfair_lock_unlock(&synth.lock)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.playing else { return }
            self.engine.pause()
        }
    }
}
