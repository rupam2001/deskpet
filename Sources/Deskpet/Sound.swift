import AVFoundation

/// Knocks, meows, hisses and purring, synthesised on the fly – no audio files.
final class SoundEngine {
    static let shared = SoundEngine()

    enum Effect { case knock, meow, chirp, hiss, crunch, thud, mew }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var purrNode: AVAudioSourceNode?
    private let purr = Purr()
    private var playing = 0
    private var configured = false
    private var cache: [String: AVAudioPCMBuffer] = [:]

    var volume: Float = Settings.shared.volume {
        didSet { if configured { engine.mainMixerNode.outputVolume = volume } }
    }

    private var enabled: Bool { Settings.shared.sounds && !Settings.shared.paused && volume > 0 }

    private func configure() {
        guard !configured else { return }
        configured = true
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let state = purr
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, list -> OSStatus in
            state.render(frames: Int(frameCount), into: UnsafeMutableAudioBufferListPointer(list))
            return noErr
        }
        purrNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
    }

    private func ensureRunning() {
        configure()
        guard !engine.isRunning else { return }
        do { try engine.start() } catch { /* no output device: stay silent */ }
    }

    private func stopIfIdle() {
        guard engine.isRunning, playing == 0, purr.target == 0, purr.level < 0.001 else { return }
        engine.pause()
    }

    func setPurring(_ on: Bool) {
        let want: Float = on && enabled ? 1 : 0
        guard want != purr.target else { return }
        purr.target = want
        if want > 0 { ensureRunning() } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.stopIfIdle() }
        }
    }

    func play(_ effect: Effect, pitch: Float = 1, gain: Float = 1) {
        guard enabled else { return }
        // A few cached variations of each sound, so repeats don't sound identical.
        let variant = Int.random(in: 0..<3)
        let key = "\(effect)-\(variant)-\(Int(pitch * 20))"
        let buffer: AVAudioPCMBuffer
        if let b = cache[key] { buffer = b } else {
            guard let b = Self.make(effect, format: format, pitch: pitch * (1 + Float(variant - 1) * 0.06)) else { return }
            cache[key] = b
            buffer = b
        }
        ensureRunning()
        guard engine.isRunning else { return }
        playing += 1
        player.volume = gain
        player.scheduleBuffer(buffer, at: nil, options: []) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.playing -= 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.stopIfIdle() }
            }
        }
        if !player.isPlaying { player.play() }
    }

    // MARK: Synthesis

    private static func make(_ effect: Effect, format: AVAudioFormat, pitch: Float) -> AVAudioPCMBuffer? {
        let sr = Float(format.sampleRate)
        let seconds: Float
        switch effect {
        case .knock: seconds = 0.55
        case .meow: seconds = 0.75
        case .mew: seconds = 0.35
        case .chirp: seconds = 0.28
        case .hiss: seconds = 1.0
        case .crunch: seconds = 0.5
        case .thud: seconds = 0.25
        }
        let n = Int(seconds * sr)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var out = [Float](repeating: 0, count: n)
        var rng = SystemRandomNumberGenerator()
        func noise() -> Float { Float.random(in: -1...1, using: &rng) }

        switch effect {
        case .knock, .thud:
            // Two (or one) woody thumps: a decaying low sine plus a short noise click.
            let hits: [Float] = effect == .knock ? [0, 0.2] : [0]
            for h in hits {
                let start = Int(h * sr)
                var lp: Float = 0
                for i in 0..<Int(0.22 * sr) where start + i < n {
                    let t = Float(i) / sr
                    let env = exp(-t * 28)
                    lp += (noise() - lp) * 0.25
                    let tone = sin(2 * .pi * (150 * pitch) * t * (1 - t * 0.8)) * 0.9 + sin(2 * .pi * 310 * pitch * t) * 0.25
                    out[start + i] += (tone * env + lp * exp(-t * 90) * 1.6) * 0.75
                }
            }
        case .meow, .mew, .chirp:
            // A buzzy source through two moving formants; pitch rises then falls.
            var phase: Float = 0
            var bp1 = Bandpass(), bp2 = Bandpass()
            for i in 0..<n {
                let t = Float(i) / sr, u = t / seconds
                let f0: Float
                let vowel: Float  // 0 "ee" … 1 "ow"
                switch effect {
                case .chirp:
                    f0 = (520 + 380 * u) * pitch
                    vowel = 0.2
                case .mew:
                    f0 = (620 + 200 * sin(.pi * u)) * pitch
                    vowel = 0.3 + 0.3 * u
                default:
                    f0 = (430 + 300 * sin(.pi * min(1, u * 1.3))) * pitch
                    vowel = u < 0.25 ? 0.15 : min(1, 0.15 + (u - 0.25) * 1.6)
                }
                phase += f0 / sr
                phase -= floor(phase)
                let src = (phase * 2 - 1) * 0.6 + noise() * 0.04
                let f1 = 500 + vowel * 400, f2 = 2300 - vowel * 1300
                let y = bp1.process(src, f: f1, q: 4, sr: sr) * 1.2 + bp2.process(src, f: f2, q: 6, sr: sr) * 0.8
                let attack = min(1, t / 0.04)
                let release = min(1, (seconds - t) / 0.12)
                out[i] = y * attack * release * 0.9
            }
        case .hiss:
            var hp: Float = 0, prev: Float = 0
            for i in 0..<n {
                let t = Float(i) / sr
                let x = noise()
                hp = 0.9 * (hp + x - prev)
                prev = x
                let env = min(1, t / 0.05) * min(1, (seconds - t) / 0.3)
                out[i] = hp * env * 0.45
            }
        case .crunch:
            // A few little noise bursts: kibble being crunched.
            for k in 0..<5 {
                let start = Int((0.05 + Float(k) * 0.09 + Float.random(in: 0...0.02)) * sr)
                var lp: Float = 0
                for i in 0..<Int(0.05 * sr) where start + i < n {
                    let t = Float(i) / sr
                    lp += (noise() - lp) * 0.5
                    out[start + i] += lp * exp(-t * 70) * 0.6
                }
            }
        }

        for ch in 0..<Int(format.channelCount) {
            guard let data = buf.floatChannelData?[ch] else { continue }
            for i in 0..<n { data[i] = out[i] }
        }
        return buf
    }
}

private struct Bandpass {
    var z1: Float = 0, z2: Float = 0
    mutating func process(_ x: Float, f: Float, q: Float, sr: Float) -> Float {
        // State-variable filter, band-pass output.
        let g = tan(.pi * min(f, sr * 0.45) / sr)
        let k = 1 / q
        let a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2
        let v3 = x - z2
        let v1 = a1 * z1 + a2 * v3
        let v2 = z2 + a2 * z1 + a3 * v3
        z1 = 2 * v1 - z1
        z2 = 2 * v2 - z2
        return v1
    }
}

/// A low rumble pulsing about 25 times a second.
private final class Purr {
    var target: Float = 0
    var level: Float = 0
    private var phase: Float = 0
    private var lp: Float = 0
    private var lp2: Float = 0
    private var t: Float = 0

    func render(frames: Int, into list: UnsafeMutableAudioBufferListPointer) {
        let sr: Float = 44_100
        for i in 0..<frames {
            level += (target - level) * 0.00008
            var s: Float = 0
            if level > 0.0005 {
                t += 1 / sr
                phase += 26 / sr
                if phase > 1 { phase -= 1 }
                // Breathing: in, out.
                let breath = 0.7 + 0.3 * sin(2 * .pi * t / 2.6)
                let pulse = pow(max(0, sin(.pi * phase)), 6)
                lp += (Float.random(in: -1...1) - lp) * 0.04
                lp2 += (lp - lp2) * 0.08
                s = lp2 * pulse * breath * level * 5
            }
            for buf in list {
                buf.mData?.assumingMemoryBound(to: Float.self)[i] = s
            }
        }
    }
}
