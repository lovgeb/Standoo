import AVFoundation
import Foundation
import StandooCore

/// Synthesizes 10 calm harmonic notification tones procedurally using AVAudioEngine.
/// Runs off the main thread on a serial queue, caches synthesized PCM buffers,
/// and stops the engine after 30 seconds of idle time to keep idle CPU near 0%.
public final class SoundEngine {
    public static let shared = SoundEngine()

    private struct BufferCacheKey: Hashable {
        let choice: SoundChoice
        let sampleRate: Double
    }

    private static let morningHarpNotes: [(start: Double, freq: Double)] = [
        (0.0, 392.0),
        (0.14, 493.88),
        (0.28, 587.33),
        (0.42, 783.99)
    ]

    private let audioQueue = DispatchQueue(label: "com.lovgeb.Standoo.soundEngine", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private let format: AVAudioFormat
    private let idleStopDelaySeconds: TimeInterval = 30.0

    private var bufferCache: [BufferCacheKey: AVAudioPCMBuffer] = [:]
    private var stopWorkItem: DispatchWorkItem?
    private var isNodeAttached = false
    private var needsGraphReconnect = false
    private var playbackToken: Int = 0
    private var configObserver: NSObjectProtocol?

    private init() {
        self.format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
            ?? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1, interleaved: false)!

        self.configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            self?.audioQueue.async {
                self?.handleConfigurationChange()
            }
        }
    }

    deinit {
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func play(_ choice: SoundChoice, volume: Double = 0.65) {
        guard choice != .none else { return }
        let clampedVol = Float(max(0.0, min(1.0, volume)))
        guard clampedVol > 0.001 else { return }

        audioQueue.async { [weak self] in
            self?.performPlay(choice, volume: clampedVol)
        }
    }

    private func performPlay(_ choice: SoundChoice, volume: Float) {
        stopWorkItem?.cancel()
        stopWorkItem = nil
        playbackToken &+= 1
        let token = playbackToken

        guard ensureEngineRunning() else { return }
        guard let buffer = cachedBuffer(for: choice) else { return }

        playerNode.volume = volume
        playerNode.stop()
        playerNode.scheduleBuffer(
            buffer,
            at: nil,
            options: [],
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            self?.audioQueue.async {
                self?.handlePlaybackCompleted(for: token)
            }
        }
        playerNode.play()
    }

    private func handlePlaybackCompleted(for token: Int) {
        guard token == playbackToken else { return }
        if playerNode.isPlaying {
            playerNode.stop()
        }
        scheduleIdleStop(for: token)
    }

    private func handleConfigurationChange() {
        stopWorkItem?.cancel()
        stopWorkItem = nil
        if playerNode.isPlaying {
            playerNode.stop()
        }
        if engine.isRunning {
            engine.stop()
        }
        needsGraphReconnect = true
    }

    private func connectGraphIfNeeded() {
        if !isNodeAttached {
            engine.attach(playerNode)
            isNodeAttached = true
            needsGraphReconnect = true
        }
        if needsGraphReconnect {
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            needsGraphReconnect = false
        }
    }

    private func ensureEngineRunning() -> Bool {
        connectGraphIfNeeded()
        if engine.isRunning {
            return true
        }
        do {
            try engine.start()
            return true
        } catch {
            if playerNode.isPlaying {
                playerNode.stop()
            }
            engine.stop()
            engine.reset()
            needsGraphReconnect = true
            connectGraphIfNeeded()
            do {
                try engine.start()
                return true
            } catch {
                return false
            }
        }
    }

    private func scheduleIdleStop(for token: Int) {
        guard token == playbackToken else { return }
        stopWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, token == self.playbackToken else { return }
            if !self.playerNode.isPlaying && self.engine.isRunning {
                self.engine.stop()
            }
        }
        stopWorkItem = work
        audioQueue.asyncAfter(deadline: .now() + idleStopDelaySeconds, execute: work)
    }

    private func cachedBuffer(for choice: SoundChoice) -> AVAudioPCMBuffer? {
        let key = BufferCacheKey(choice: choice, sampleRate: sampleRate)
        if let existing = bufferCache[key] {
            return existing
        }
        guard let synthesized = synthesizeBuffer(for: choice) else {
            return nil
        }
        bufferCache[key] = synthesized
        return synthesized
    }

    private func synthesizeBuffer(for choice: SoundChoice) -> AVAudioPCMBuffer? {
        let duration: Double
        switch choice {
        case .none: return nil
        case .woodTap, .glassPing: duration = 0.45
        case .waterDrop, .gentlePulse: duration = 0.70
        case .softChime, .crystalReturn: duration = 1.35
        case .morningHarp: duration = 1.60
        case .windBreeze: duration = 1.80
        case .singingBowl, .zenGong: duration = 2.40
        }

        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        guard let samples = buffer.floatChannelData?[0] else { return nil }

        let twoPi = 2.0 * Double.pi
        let harpNotes = Self.morningHarpNotes
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let value: Double

            switch choice {
            case .none:
                value = 0
            case .softChime:
                let env = exp(-t * 3.1) * min(1.0, t / 0.015)
                let note1 = sin(twoPi * 523.25 * t) * 0.50
                let note2 = sin(twoPi * 659.25 * t) * 0.28 * exp(-t * 1.2)
                let shimmer = sin(twoPi * 1046.5 * t) * 0.14 * exp(-t * 2.5)
                value = (note1 + note2 + shimmer) * env
            case .crystalReturn:
                let env1 = exp(-t * 3.6) * min(1.0, t / 0.012)
                let t2 = max(0.0, t - 0.16)
                let env2 = t > 0.16 ? exp(-t2 * 2.8) * min(1.0, t2 / 0.015) : 0.0
                value = sin(twoPi * 587.33 * t) * 0.36 * env1 + sin(twoPi * 880.0 * t2) * 0.42 * env2
            case .singingBowl:
                let env = exp(-t * 1.25) * min(1.0, t / 0.06)
                let wobble = 1.0 + 0.08 * sin(twoPi * 4.2 * t)
                value = (sin(twoPi * 256.0 * t) * 0.55 + sin(twoPi * 516.0 * t) * 0.24 + sin(twoPi * 768.0 * t) * 0.10) * env * wobble
            case .waterDrop:
                let env = exp(-t * 8.0) * min(1.0, t / 0.008)
                let freq = 420.0 + 520.0 * (1.0 - exp(-t * 12.0))
                value = sin(twoPi * freq * t) * env * 0.60
            case .woodTap:
                let env = exp(-t * 18.0) * min(1.0, t / 0.003)
                value = (sin(twoPi * 360.0 * t) * 0.55 + sin(twoPi * 720.0 * t) * 0.22) * env
            case .windBreeze:
                let env = sin(Double.pi * min(1.0, t / duration))
                let slowMod = 0.6 + 0.4 * sin(twoPi * 0.8 * t)
                let noise = sin(twoPi * 220.0 * t + sin(twoPi * 3.1 * t) * 2.0) * 0.15
                let airy = sin(twoPi * 329.63 * t) * 0.18 + sin(twoPi * 493.88 * t) * 0.12
                value = (noise + airy) * env * slowMod
            case .morningHarp:
                var sum = 0.0
                for n in harpNotes where t >= n.start {
                    let dt = t - n.start
                    let env = exp(-dt * 2.6) * min(1.0, dt / 0.01)
                    sum += sin(twoPi * n.freq * dt) * 0.22 * env
                }
                value = sum
            case .zenGong:
                let env = exp(-t * 1.1) * min(1.0, t / 0.03)
                value = (sin(twoPi * 174.61 * t) * 0.55 + sin(twoPi * 261.63 * t) * 0.25 + sin(twoPi * 392.0 * t) * 0.12) * env
            case .glassPing:
                let env = exp(-t * 10.0) * min(1.0, t / 0.004)
                value = (sin(twoPi * 1318.5 * t) * 0.42 + sin(twoPi * 2637.0 * t) * 0.12) * env
            case .gentlePulse:
                let env = sin(Double.pi * min(1.0, t / duration))
                value = (sin(twoPi * 440.0 * t) * 0.28 + sin(twoPi * 659.25 * t) * 0.12) * env * env
            }

            samples[i] = Float(max(-0.95, min(0.95, value)))
        }
        return buffer
    }
}
