import AVFoundation
import CoreAudio
import CCore

/// All sounds are synthesised at launch and mixed in C on the audio thread, with a small
/// hardware buffer so a hit is heard within a few milliseconds.
final class Audio {
    enum Cue: Int { case hit, kill, miss, track, count, go, end, escape, early }
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?, observer: Any?
    private var rate: Double = 48000
    private(set) var bufferMs: Double = 0
    private var set = SoundSettings()

    func start() {
        let out = engine.outputNode
        rate = max(out.outputFormat(forBus: 0).sampleRate, 8000)
        if let u = out.audioUnit {
            var frames: UInt32 = 64
            var dev = AudioDeviceID(0), sz = UInt32(MemoryLayout<AudioDeviceID>.size)
            if AudioUnitGetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, &sz) == noErr {
                var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
                var s = UInt32(MemoryLayout<UInt32>.size); AudioObjectGetPropertyData(dev, &a, 0, nil, &s, &frames)
            }
            bufferMs = Double(frames) / rate * 1000
        }
        let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let n = AVAudioSourceNode(format: f) { _, _, count, list -> OSStatus in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard b.count >= 2, let l = b[0].mData, let r = b[1].mData else { return noErr }
            fv_audio_render(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), Int32(count)); return noErr
        }
        node = n; engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: f)
        try? engine.start()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                // Headphones plugged in or output switched: rebuild for the new device and sample rate.
                guard let s = self else { return }
                s.engine.stop(); if let n = s.node { s.engine.detach(n); s.node = nil }
                s.start(); s.apply(s.set)
            }
        }
    }

    func apply(_ s: SoundSettings) {
        set = s; fv_audio_volume(s.volume * s.volume * 1.3)
        load(.hit, voice(s.hit, 1)); load(.kill, voice(s.kill, 1))
        load(.miss, tone(0.07) { t in (sinf(2 * .pi * 130 * t) * 0.5 + (Float.random(in: -1...1)) * 0.10) * expf(-t * 55) * 0.55 })
        load(.track, tone(0.022) { t in sinf(2 * .pi * 1900 * t) * expf(-t * 260) * 0.30 })
        load(.count, tone(0.09) { t in sinf(2 * .pi * 660 * t) * expf(-t * 40) * 0.35 })
        load(.go, tone(0.22) { t in (sinf(2 * .pi * 990 * t) + 0.4 * sinf(2 * .pi * 1980 * t)) * expf(-t * 18) * 0.35 })
        load(.end, tone(0.9) { t in
            let a = sinf(2 * .pi * 523.25 * t), b = t > 0.09 ? sinf(2 * .pi * 659.25 * t) : 0, c = t > 0.18 ? sinf(2 * .pi * 783.99 * t) : 0
            return (a + b + c) * expf(-t * 5) * 0.2 })
        load(.escape, tone(0.10) { t in sinf(2 * .pi * (420 - 1800 * t) * t) * expf(-t * 35) * 0.25 })
        load(.early, tone(0.16) { t in (sinf(2 * .pi * 196 * t) > 0 ? 1 : -1) * expf(-t * 22) * 0.16 })
    }
    private func load(_ c: Cue, _ d: [Float]) { fv_audio_set(Int32(c.rawValue), d, Int32(d.count)) }
    private func tone(_ len: Float, _ f: (Float) -> Float) -> [Float] {
        let n = Int(Double(len) * rate), fade = max(Int(rate * 0.002), 1)
        return (0..<n).map { i in f(Float(Double(i) / rate)) * min(1, Float(n - i) / Float(fade)) }
    }
    private func voice(_ s: HitSound, _ g: Float) -> [Float] {
        switch s {
        case .none: return []
        case .tick: return tone(0.05) { t in (sinf(2 * .pi * 2300 * t) * expf(-t * 160) + sinf(2 * .pi * 3700 * t) * 0.4 * expf(-t * 240)) * 0.6 * g }
        case .pop: return tone(0.11) { t in sinf(2 * .pi * (360 * t + 520 / 38 * (1 - expf(-38 * t)))) * expf(-t * 36) * 0.75 * g }
        case .bell: return tone(0.5) { t in (sinf(2 * .pi * 1318 * t) + 0.5 * sinf(2 * .pi * 2637 * t) * expf(-t * 6) + 0.25 * sinf(2 * .pi * 4186 * t) * expf(-t * 14)) * expf(-t * 11) * 0.33 * g }
        case .thock: return tone(0.09) { t in (sinf(2 * .pi * (190 + 130 * expf(-t * 90)) * t) * expf(-t * 48) + Float.random(in: -1...1) * 0.35 * expf(-t * 420)) * 0.9 * g }
        case .glass: return tone(0.35) { t in (sinf(2 * .pi * 2793 * t) + 0.6 * sinf(2 * .pi * 4467 * t) * expf(-t * 9) + 0.4 * sinf(2 * .pi * 6271 * t) * expf(-t * 18)) * expf(-t * 17) * 0.26 * g }
        case .coin: return tone(0.3) { t in (sinf(2 * .pi * (t < 0.06 ? 988 : 1319) * t)) * expf(-max(t - 0.06, 0) * 14) * 0.36 * g }
        }
    }

    func play(_ c: Cue, gain: Float = 1, pan: Float = 0, rate: Float = 1) {
        fv_audio_play(Int32(c.rawValue), gain, set.spatial ? pan : 0, rate)
    }

}
