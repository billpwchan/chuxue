import AVFoundation
import os

/// Synthesised fireworks: the launch thump, the boom that arrives late from far away, and the
/// crackle of glitter. Nothing is sampled, so there are no sound files to license.
final class Sfx {
    private struct Voice {
        enum Kind { case boom, crackle, launch }
        var kind: Kind
        var start: Int          // frame to begin
        var len: Int
        var pan: Float          // -1 … 1
        var gain: Float
        var size: Float
        var lp: Float = 0       // filter states
        var lp2: Float = 0
        var phase: Float = 0
        var seed: UInt32
    }

    private final class State {
        var lock = os_unfair_lock()
        var voices: [Voice] = []
        var pending: [Voice] = []
        var frame = 0
        var volume: Float = 0.5
        var limiter: Float = 1
    }

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode!
    private let state = State()
    private let sr: Double
    private var running = false
    var enabled = false { didSet { enabled ? start() : stop() } }
    var volume: Float = 0.5 { didSet { os_unfair_lock_lock(&state.lock); state.volume = volume; os_unfair_lock_unlock(&state.lock) } }
    /// Screen geometry for panning and for the speed-of-sound delay.
    var span: (minX: Float, width: Float, height: Float) = (0, 1440, 900)

    init() {
        sr = engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? engine.outputNode.outputFormat(forBus: 0).sampleRate : 48000
        let st = state
        let rate = Float(sr)
        node = AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!) { _, _, count, abl in
            let buf = UnsafeMutableAudioBufferListPointer(abl)
            guard buf.count >= 2, let l = buf[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = buf[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let n = Int(count)
            for i in 0..<n { l[i] = 0; r[i] = 0 }
            os_unfair_lock_lock(&st.lock)
            if !st.pending.isEmpty { st.voices.append(contentsOf: st.pending); st.pending.removeAll() }
            let vol = st.volume
            var vi = 0
            while vi < st.voices.count {
                var v = st.voices[vi]
                let gl = sqrt(0.5 * (1 - v.pan)) * v.gain * vol, gr = sqrt(0.5 * (1 + v.pan)) * v.gain * vol
                for i in 0..<n {
                    let t = st.frame + i - v.start
                    if t < 0 || t >= v.len { continue }
                    let x = Float(t) / rate
                    v.seed = v.seed &* 1664525 &+ 1013904223
                    let white = Float(v.seed >> 8) / Float(1 << 24) * 2 - 1
                    var s: Float = 0
                    switch v.kind {
                    case .boom:
                        // A low body that drops in pitch, under filtered noise whose cutoff falls with distance.
                        let f = 46 + 70 * exp(-x * 9)
                        v.phase += f / rate
                        let body = sin(v.phase * 2 * .pi) * exp(-x * 5.5) * 0.9
                        let cut = 0.06 * exp(-x * 2.2) + 0.012
                        v.lp += (white - v.lp) * cut
                        v.lp2 += (v.lp - v.lp2) * cut
                        let env = (1 - exp(-x * 260)) * exp(-x * (2.4 / max(v.size, 0.4)))
                        s = (body + v.lp2 * 7) * env
                    case .crackle:
                        // Sparse pops: a decaying chance of a click, each one a short burst of bright noise.
                        let rateNow = 900 * exp(-x * 2.6) * v.size
                        if Float(v.seed & 0xFFFF) / 65536 < rateNow / rate { v.lp = 1 }
                        v.lp *= 0.86
                        s = white * v.lp * 0.7
                    case .launch:
                        let thump = sin(2 * .pi * (70 - 30 * x) * x) * exp(-x * 30) * 0.8
                        v.lp += (white - v.lp) * 0.08
                        let hiss = v.lp * exp(-x * 3) * 0.25 * (1 - exp(-x * 40))
                        s = thump + hiss
                    }
                    l[i] += s * gl; r[i] += s * gr
                }
                st.voices[vi] = v
                if st.frame + n - v.start >= v.len { st.voices.swapAt(vi, st.voices.count - 1); st.voices.removeLast() } else { vi += 1 }
            }
            // A soft limiter, so a finale of overlapping booms swells instead of clipping.
            var peak: Float = 0
            for i in 0..<n { peak = max(peak, abs(l[i]), abs(r[i])) }
            let want: Float = peak > 0.85 ? 0.85 / peak : 1
            for i in 0..<n {
                st.limiter += (want - st.limiter) * (want < st.limiter ? 0.02 : 0.0005)
                l[i] = tanh(l[i] * st.limiter); r[i] = tanh(r[i] * st.limiter)
            }
            st.frame += n
            os_unfair_lock_unlock(&st.lock)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2))
    }

    private func start() {
        guard !running else { return }
        do { try engine.start(); running = true } catch { NSLog("初雪 sfx: \(error)") }
    }

    private func stop() {
        guard running else { return }
        engine.pause(); running = false
        os_unfair_lock_lock(&state.lock); state.voices.removeAll(); state.pending.removeAll(); os_unfair_lock_unlock(&state.lock)
    }

    private func add(_ kind: Voice.Kind, x: Float, delay: Double, len: Double, gain: Float, size: Float) {
        guard enabled, running else { return }
        os_unfair_lock_lock(&state.lock)
        let pan = clampf(((x - span.minX) / max(span.width, 1)) * 2 - 1, -1, 1) * 0.7
        state.pending.append(Voice(kind: kind, start: state.frame + Int(delay * sr), len: Int(len * sr), pan: pan, gain: gain, size: size,
                                   seed: UInt32.random(in: 1...UInt32.max)))
        os_unfair_lock_unlock(&state.lock)
    }

    func launch(x: Float, size: Float) { add(.launch, x: x, delay: 0, len: 0.9, gain: 0.25 + 0.15 * size, size: size) }

    /// The boom arrives after the light, later the higher and bigger the shell (a compressed speed of sound).
    func boom(at p: V2, size: Float, crackle: Bool) {
        let height: Float = max(0, span.height - p.y)
        let reach: Float = span.height * 0.5 + height * 0.6
        let dist: Float = reach * (0.8 + 0.4 * size)
        let delay = Double(clampf(dist / span.height * 0.9, 0.25, 1.8))
        add(.boom, x: p.x, delay: delay, len: 3.2, gain: 0.5 + 0.35 * size, size: size)
        if crackle { add(.crackle, x: p.x, delay: delay + 0.35, len: 2.2, gain: 0.32, size: 1) }
    }

    func crackle(x: Float, n: Int) { add(.crackle, x: x, delay: 0.3, len: 0.8 + 0.12 * Double(n), gain: 0.18 + 0.03 * Float(n), size: 0.4 + 0.1 * Float(n)) }
}
