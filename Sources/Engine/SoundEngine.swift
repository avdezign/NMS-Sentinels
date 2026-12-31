import Foundation
import AVFoundation

public final class SoundEngine {
    public static let shared = SoundEngine()

    public var isMuted: Bool = false

    private let engine = AVAudioEngine()
    private let playerNodes: [AVAudioPlayerNode]
    private var nextNodeIndex = 0
    private let sampleRate: Double = 44100.0
    private let format: AVAudioFormat
    private var buffers: [SFX: AVAudioPCMBuffer] = [:]
    private var isStarted = false

    public enum SFX: CaseIterable {
        case step, jetpack, land, emp, crash, shield, pickup, levelWarp, death
    }

    private init() {
        self.format = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 1)!
        self.playerNodes = (0..<6).map { _ in AVAudioPlayerNode() }

        for node in playerNodes {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        engine.mainMixerNode.outputVolume = 0.42

        for sfx in SFX.allCases {
            buffers[sfx] = synthesize(sfx)
        }
    }

    private func ensureStarted() -> Bool {
        if isStarted { return true }
        do {
            try engine.start()
            isStarted = true
            return true
        } catch {
            return false
        }
    }

    public func play(_ sfx: SFX) {
        guard !isMuted, let buf = buffers[sfx], ensureStarted() else { return }
        let node = playerNodes[nextNodeIndex]
        nextNodeIndex = (nextNodeIndex + 1) % playerNodes.count
        node.stop()
        node.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        node.play()
    }

    private func makeBuffer(duration: Double, generator: (Double, Double) -> Float) -> AVAudioPCMBuffer {
        let count = AVAudioFrameCount(duration * sampleRate)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buf.frameLength = count
        let ptr = buf.floatChannelData![0]
        for i in 0..<Int(count) {
            let t = Double(i) / sampleRate
            ptr[i] = max(-0.95, min(0.95, generator(t, duration)))
        }
        return buf
    }

    private func synthesize(_ sfx: SFX) -> AVAudioPCMBuffer {
        var noiseState: UInt32 = 123456789
        func whiteNoise() -> Double {
            noiseState = noiseState &* 1664525 &+ 1013904223
            return (Double(noiseState) / Double(UInt32.max)) * 2.0 - 1.0
        }

        switch sfx {
        case .step:
            return makeBuffer(duration: 0.06) { t, d in
                let env = Float(exp(-t * 60.0))
                let thud = Float(sin(2.0 * .pi * (140.0 - t * 900.0) * t)) * 0.45
                let grit = Float(whiteNoise()) * 0.14
                return (thud + grit) * env * 0.45
            }

        case .jetpack:
            return makeBuffer(duration: 0.52) { t, d in
                let env = Float(sin(min(1.0, t / d) * .pi))
                let freq = 110.0 + (t / d) * 260.0
                let hum = Float(sin(2.0 * .pi * freq * t)) * 0.25
                let roar = Float(whiteNoise()) * 0.35
                return (hum + roar) * env * 0.65
            }

        case .land:
            return makeBuffer(duration: 0.14) { t, _ in
                let env = Float(exp(-t * 28.0))
                let boom = Float(sin(2.0 * .pi * (115.0 * exp(-t * 9.0)) * t))
                let dust = Float(whiteNoise()) * 0.25
                return (boom * 0.7 + dust) * env * 0.65
            }

        case .emp:
            return makeBuffer(duration: 0.42) { t, d in
                let env = Float(exp(-t * 7.5))
                let sweep = 980.0 * exp(-t * 6.5) + 90.0
                let wave = Float(sin(2.0 * .pi * sweep * t) + 0.5 * sin(2.0 * .pi * sweep * 2.13 * t))
                let zap = Float(whiteNoise()) * Float(exp(-t * 16.0)) * 0.45
                return (wave * 0.42 + zap) * env * 0.8
            }

        case .crash:
            return makeBuffer(duration: 0.32) { t, _ in
                let env = Float(exp(-t * 11.0))
                let clang = Float(sin(2.0 * .pi * 240.0 * t) * 0.35 + sin(2.0 * .pi * 590.0 * t) * 0.22)
                let boom = Float(sin(2.0 * .pi * (95.0 * exp(-t * 6.0)) * t)) * 0.55
                let crunch = Float(whiteNoise()) * 0.45
                return (clang + boom + crunch) * env * 0.75
            }

        case .shield:
            return makeBuffer(duration: 0.34) { t, _ in
                let env = Float(exp(-t * 9.0))
                let f1 = Float(sin(2.0 * .pi * 523.25 * t))
                let f2 = Float(sin(2.0 * .pi * 783.99 * t)) * 0.6
                let shimmer = Float(sin(2.0 * .pi * 1567.98 * t)) * 0.25
                return (f1 + f2 + shimmer) * env * 0.55
            }

        case .pickup:
            return makeBuffer(duration: 0.24) { t, _ in
                let f = t < 0.09 ? 587.33 : 880.0
                let env = Float(exp(-((t < 0.09 ? t : (t - 0.09)) * 18.0)))
                let tone = Float(sin(2.0 * .pi * f * t) + 0.35 * sin(2.0 * .pi * f * 2.0 * t))
                return tone * env * 0.48
            }

        case .levelWarp:
            return makeBuffer(duration: 0.65) { t, d in
                let env = Float(sin(min(1.0, t / d) * .pi)) * Float(exp(-t * 1.8))
                let c1 = Float(sin(2.0 * .pi * 261.63 * t))
                let c2 = Float(sin(2.0 * .pi * 392.00 * t))
                let c3 = Float(sin(2.0 * .pi * 523.25 * t))
                let c4 = Float(sin(2.0 * .pi * 659.25 * t))
                return (c1 + c2 + c3 + c4) * 0.22 * env
            }

        case .death:
            return makeBuffer(duration: 0.55) { t, d in
                let env = Float(exp(-t * 3.8))
                let f = 320.0 * exp(-t * 3.2) + 45.0
                let saw = Float(sin(2.0 * .pi * f * t) + 0.5 * sin(2.0 * .pi * f * 1.5 * t))
                let grit = Float(whiteNoise()) * Float(exp(-t * 9.0)) * 0.3
                return (saw * 0.48 + grit) * env * 0.78
            }
        }
    }
}
