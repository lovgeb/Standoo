import AVFoundation
import Foundation
import StandooCore

/// Phase-locked acoustic cues mirroring LookAway v2.5.2 choreography
/// and upgrading Standoo's break, wellness, and onboarding sound design.
public enum AcousticCue: String, CaseIterable, Sendable {
    // Wellness phase-locked cues (auto-silenced during active screen capture when policy is enabled)
    case blink
    case posture
    case standUp
    case customUnfold
    case customFold
    case reminderTicked
    case holdOrbTap

    // Break lifecycle cues (warm organic harmonic resonance)
    case preBreakWarning
    case breakStart
    case breakEnd

    // Onboarding 4-track ambient/transition beat sequences (LookAway v2.5.2 exact beat sheets)
    case onboarding1
    case onboarding2
    case onboarding3
    case onboarding4

    // Subtle tactile transition feedback
    case poof

    /// LookAway v2.5.2 pre-beat anticipation lead applied to onboarding beat timestamps (`0x100310484`).
    public static let onboardingPreBeatLeadSeconds: TimeInterval = 0.15

    /// Audio-visual phase-lock delay aligned to each cue's visual climax frame (`0x10050cc10`).
    public var syncDelaySeconds: TimeInterval {
        switch self {
        case .blink: return 0.65
        case .posture: return 0.85
        case .standUp: return 0.80
        case .customUnfold: return 0.545
        default: return 0.0
        }
    }

    /// Identifies wellness-associated cues muted automatically during screen capture (`0x10050b728`).
    public var isWellnessCue: Bool {
        switch self {
        case .blink, .posture, .standUp, .customUnfold, .customFold, .reminderTicked, .holdOrbTap:
            return true
        case .preBreakWarning, .breakStart, .breakEnd, .onboarding1, .onboarding2, .onboarding3, .onboarding4, .poof:
            return false
        }
    }

    /// Raw beat timestamps (seconds) extracted from LookAway v2.5.2 (`0x1011340c8..0x101134218`).
    public var rawBeatTimestamps: [TimeInterval] {
        switch self {
        case .onboarding1:
            return [0.0, 0.245, 0.5, 0.745, 0.995, 1.245, 1.5]
        case .onboarding2:
            return [0.0, 0.245, 0.49, 0.75, 0.995, 1.245, 1.495, 1.745, 2.0]
        case .onboarding3:
            return [0.0, 0.245, 0.5, 0.76, 0.995, 1.24, 1.485, 1.72, 1.995]
        case .onboarding4:
            return [0.0, 0.24, 0.49, 0.75, 0.995, 1.24, 1.505, 1.745, 1.99]
        default:
            return []
        }
    }

    /// Phase-compensated beat timestamps (`raw - 0.15s`, clamped to `>= 0.0`) for visual beat sync.
    public var beatTimestamps: [TimeInterval] {
        rawBeatTimestamps.map { max(0.0, $0 - Self.onboardingPreBeatLeadSeconds) }
    }

    /// Returns the onboarding cue cycling across tracks `1...4`.
    public static func onboardingTrack(_ trackIndex: Int) -> AcousticCue {
        let normalized = ((trackIndex - 1) % 4 + 4) % 4
        switch normalized {
        case 0: return .onboarding1
        case 1: return .onboarding2
        case 2: return .onboarding3
        default: return .onboarding4
        }
    }
}

/// Organic procedural synthesizer using a lazy, auto-stopping stereo 48kHz AVAudioEngine.
/// Replaces harsh sine beeps with warm filtered marimba, glass bell, singing-bowl, and harmonic synthesis.
public final class SoundEngine {
    public static let shared = SoundEngine()

    private let audioQueue = DispatchQueue(label: "com.standoo.audio-engine", qos: .userInteractive)
    private let stateLock = NSLock()

    private let engine = AVAudioEngine()
    private let voiceCount = 3
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoiceIndex: Int = 0
    private var activeVoicePlayCount: Int = 0
    private var isGraphConfigured = false

    private let sampleRate: Double = 48_000
    private let format: AVAudioFormat
    private var bufferCache: [String: AVAudioPCMBuffer] = [:]

    private var stopWorkItem: DispatchWorkItem?
    private var scheduledWorkItems: [DispatchWorkItem] = []
    private var playbackToken: Int = 0

    private var _muteNonCriticalDuringScreenRecording: Bool = true
    private var _manualScreenCaptureActive: Bool = false
    private var _isScreenCaptureActiveProvider: (() -> Bool)?

    public var muteNonCriticalDuringScreenRecording: Bool {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _muteNonCriticalDuringScreenRecording
        }
        set {
            stateLock.lock()
            _muteNonCriticalDuringScreenRecording = newValue
            stateLock.unlock()
        }
    }

    public var isScreenCaptureActiveProvider: (() -> Bool)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _isScreenCaptureActiveProvider
        }
        set {
            stateLock.lock()
            _isScreenCaptureActiveProvider = newValue
            stateLock.unlock()
        }
    }

    public var isScreenCaptureActive: Bool {
        stateLock.lock()
        let manual = _manualScreenCaptureActive
        let provider = _isScreenCaptureActiveProvider
        stateLock.unlock()
        if manual { return true }
        return provider?() ?? false
    }

    private init() {
        let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)
            ?? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
        self.format = stereoFormat
    }

    public func setScreenCaptureActive(_ active: Bool) {
        stateLock.lock()
        _manualScreenCaptureActive = active
        stateLock.unlock()
    }

    public func shouldMute(_ cue: AcousticCue) -> Bool {
        guard muteNonCriticalDuringScreenRecording else { return false }
        return cue.isWellnessCue && isScreenCaptureActive
    }

    public func shouldMute(_ choice: SoundChoice, isWellnessCue: Bool = false) -> Bool {
        guard choice != .none else { return true }
        guard muteNonCriticalDuringScreenRecording else { return false }
        return isWellnessCue && isScreenCaptureActive
    }

    /// Preserved backward-compatible API for playing user-selected break/reminder tones.
    public func play(_ choice: SoundChoice, volume: Double = 0.65) {
        play(choice, volume: volume, isWellnessCue: false, syncDelay: 0.0)
    }

    /// Enhanced SoundChoice playback supporting wellness screen-capture muting and phase-lock delay.
    public func play(
        _ choice: SoundChoice,
        volume: Double = 0.65,
        isWellnessCue: Bool,
        syncDelay: TimeInterval = 0.0
    ) {
        guard choice != .none else { return }
        guard !shouldMute(choice, isWellnessCue: isWellnessCue) else { return }

        let clampedVol = Float(max(0.0, min(1.0, volume)))
        guard clampedVol > 0.001 else { return }

        let token = currentToken()
        let safeDelay = max(0.0, syncDelay)
        let cacheKey = "choice.\(choice.rawValue)"

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard !self.shouldMute(choice, isWellnessCue: isWellnessCue) else { return }
            let buffer = self.cachedOrSynthesize(key: cacheKey) {
                self.synthesizeChoice(choice)
            }
            guard let buffer else { return }
            self.scheduleOnVoice(buffer: buffer, volume: clampedVol, token: token, onComplete: nil)
        }

        enqueue(work: work, delay: safeDelay)
    }

    /// Plays a phase-locked `AcousticCue` with optional visual beat callbacks and completion handler.
    public func playCue(
        _ cue: AcousticCue,
        volume: Double = 0.65,
        respectsSyncDelay: Bool = true,
        onBeat: ((Int) -> Void)? = nil,
        onComplete: (() -> Void)? = nil
    ) {
        guard !shouldMute(cue) else {
            if let onComplete {
                DispatchQueue.main.async(execute: onComplete)
            }
            return
        }

        let clampedVol = Float(max(0.0, min(1.0, volume)))
        guard clampedVol > 0.001 else {
            if let onComplete {
                DispatchQueue.main.async(execute: onComplete)
            }
            return
        }

        let delay = respectsSyncDelay ? cue.syncDelaySeconds : 0.0
        let token = currentToken()
        let cacheKey = "cue.\(cue.rawValue)"

        if let onBeat {
            let beats = cue.beatTimestamps
            for (index, offset) in beats.enumerated() {
                let beatWork = DispatchWorkItem {
                    onBeat(index)
                }
                trackScheduledItem(beatWork)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + offset, execute: beatWork)
            }
        }

        let playWork = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard !self.shouldMute(cue) else {
                if let onComplete {
                    DispatchQueue.main.async(execute: onComplete)
                }
                return
            }
            let buffer = self.cachedOrSynthesize(key: cacheKey) {
                self.synthesizeCue(cue)
            }
            guard let buffer else {
                if let onComplete {
                    DispatchQueue.main.async(execute: onComplete)
                }
                return
            }
            self.scheduleOnVoice(buffer: buffer, volume: clampedVol, token: token, onComplete: onComplete)
        }

        enqueue(work: playWork, delay: delay)
    }

    /// Plays one of the 4 onboarding ambient/transition tracks (cycles `1...4`, volume `0.8` baseline).
    public func playOnboardingTrack(
        _ trackIndex: Int,
        volume: Double = 0.8,
        onBeat: ((Int) -> Void)? = nil,
        onComplete: (() -> Void)? = nil
    ) {
        let cue = AcousticCue.onboardingTrack(trackIndex)
        playCue(cue, volume: volume, respectsSyncDelay: false, onBeat: onBeat, onComplete: onComplete)
    }

    /// Cancels all pending delayed cues/beat callbacks and stops active voices cleanly.
    public func stopAll() {
        stateLock.lock()
        playbackToken &+= 1
        let itemsToCancel = scheduledWorkItems
        scheduledWorkItems.removeAll()
        stopWorkItem?.cancel()
        stopWorkItem = nil
        stateLock.unlock()

        for item in itemsToCancel {
            item.cancel()
        }

        audioQueue.async { [weak self] in
            guard let self = self else { return }
            for voice in self.voices where voice.isPlaying {
                voice.stop()
            }
            self.activeVoicePlayCount = 0
            if self.engine.isRunning {
                self.engine.stop()
            }
        }
    }

    // MARK: - Scheduling & Lazy Lifecycle

    private func currentToken() -> Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return playbackToken
    }

    private func trackScheduledItem(_ item: DispatchWorkItem) {
        stateLock.lock()
        scheduledWorkItems.removeAll { $0.isCancelled }
        if scheduledWorkItems.count > 128 {
            scheduledWorkItems.removeFirst(scheduledWorkItems.count - 128)
        }
        scheduledWorkItems.append(item)
        stateLock.unlock()
    }

    private func enqueue(work: DispatchWorkItem, delay: TimeInterval) {
        trackScheduledItem(work)
        if delay <= 0.001 {
            audioQueue.async(execute: work)
        } else {
            audioQueue.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cachedOrSynthesize(key: String, builder: () -> AVAudioPCMBuffer?) -> AVAudioPCMBuffer? {
        if let existing = bufferCache[key] {
            return existing
        }
        guard let created = builder() else { return nil }
        bufferCache[key] = created
        return created
    }

    private func ensureEngineRunning() {
        if !isGraphConfigured {
            voices = (0..<voiceCount).map { _ in AVAudioPlayerNode() }
            for voice in voices {
                engine.attach(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: format)
            }
            isGraphConfigured = true
        }
        if !engine.isRunning {
            try? engine.start()
        }
    }

    private func scheduleOnVoice(
        buffer: AVAudioPCMBuffer,
        volume: Float,
        token: Int,
        onComplete: (() -> Void)?
    ) {
        guard token == currentToken() else { return }

        stateLock.lock()
        stopWorkItem?.cancel()
        stopWorkItem = nil
        stateLock.unlock()

        ensureEngineRunning()
        guard !voices.isEmpty else { return }

        let voice = voices[nextVoiceIndex]
        nextVoiceIndex = (nextVoiceIndex + 1) % voices.count

        voice.volume = volume
        if voice.isPlaying {
            voice.stop()
        }

        activeVoicePlayCount += 1
        voice.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
            guard let self = self else { return }
            self.audioQueue.async {
                self.activeVoicePlayCount = max(0, self.activeVoicePlayCount - 1)
                if self.activeVoicePlayCount == 0 {
                    self.scheduleIdleStop(for: token)
                }
                if let onComplete, token == self.currentToken() {
                    DispatchQueue.main.async(execute: onComplete)
                }
            }
        }
        voice.play()
    }

    private func scheduleIdleStop(for token: Int) {
        guard token == currentToken() else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, token == self.currentToken() else { return }
            self.audioQueue.async {
                guard self.activeVoicePlayCount == 0, self.engine.isRunning else { return }
                let anyPlaying = self.voices.contains { $0.isPlaying }
                if !anyPlaying {
                    self.engine.stop()
                }
            }
        }

        stateLock.lock()
        stopWorkItem?.cancel()
        stopWorkItem = work
        stateLock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - Stereo Buffer DSP Helpers

    private func makeStereoBuffer(duration: Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(max(1, Int(duration * sampleRate)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return nil
        }
        buffer.frameLength = frames
        if let ch0 = buffer.floatChannelData?[0], let ch1 = buffer.floatChannelData?[1] {
            ch0.initialize(repeating: 0, count: Int(frames))
            ch1.initialize(repeating: 0, count: Int(frames))
        }
        return buffer
    }

    private struct StereoFilterState {
        var lpL: Double = 0
        var lp2L: Double = 0
        var lpR: Double = 0
        var lp2R: Double = 0

        mutating func lowPass(left: Double, right: Double, cutoffHz: Double, sampleRate: Double) -> (Double, Double) {
            let clamped = max(80.0, min(sampleRate * 0.42, cutoffHz))
            let a = 1.0 - exp(-2.0 * Double.pi * clamped / sampleRate)
            lpL += a * (left - lpL)
            lp2L += a * (lpL - lp2L)
            lpR += a * (right - lpR)
            lp2R += a * (lpR - lp2R)
            return (lp2L, lp2R)
        }
    }

    private struct DeterministicNoise {
        private var state: UInt64 = 0x51A7_D00C_1234_5678

        mutating func nextSigned() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let shifted = (state >> 33) & 0x7FFF_FFFF
            return (Double(shifted) / Double(0x3FFF_FFFF)) - 1.0
        }
    }

    private enum Timbre {
        case marimba
        case glassBell
        case warmPad
        case singingBowl
        case harpPluck
    }

    private func addNote(
        to buffer: AVAudioPCMBuffer,
        start: Double,
        duration: Double,
        frequency: Double,
        amplitude: Double,
        pan: Double = 0.0,
        attack: Double = 0.008,
        decayRate: Double = 3.2,
        cutoffHz: Double = 2800.0,
        detuneHz: Double = 0.45,
        timbre: Timbre
    ) {
        guard let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else { return }

        let totalFrames = Int(buffer.frameLength)
        let startFrame = max(0, Int(start * sampleRate))
        let noteFrames = max(1, Int(duration * sampleRate))
        let endFrame = min(totalFrames, startFrame + noteFrames)
        guard startFrame < endFrame else { return }

        let twoPi = 2.0 * Double.pi
        let panAngle = (max(-1.0, min(1.0, pan)) + 1.0) * (Double.pi * 0.25)
        let gainL = cos(panAngle)
        let gainR = sin(panAngle)
        let releaseFrames = max(1, min(noteFrames / 4, Int(0.06 * sampleRate)))

        var filter = StereoFilterState()
        var noise = DeterministicNoise()

        for frame in startFrame..<endFrame {
            let localFrame = frame - startFrame
            let t = Double(localFrame) / sampleRate
            let attackEnv = attack > 0 ? min(1.0, 0.5 - 0.5 * cos(Double.pi * min(1.0, t / attack))) : 1.0
            let releaseEnv: Double
            let framesLeft = endFrame - frame
            if framesLeft < releaseFrames {
                releaseEnv = Double(framesLeft) / Double(releaseFrames)
            } else {
                releaseEnv = 1.0
            }

            let env: Double
            var sampleL = 0.0
            var sampleR = 0.0
            let fL = frequency - detuneHz * 0.5
            let fR = frequency + detuneHz * 0.5

            switch timbre {
            case .marimba:
                env = attackEnv * exp(-t * decayRate) * releaseEnv
                let overEnv = exp(-t * (decayRate * 3.1))
                let bodyL = sin(twoPi * fL * t) * 0.72 + sin(twoPi * fL * 3.98 * t) * 0.20 * overEnv + sin(twoPi * fL * 9.2 * t) * 0.05 * exp(-t * 24.0)
                let bodyR = sin(twoPi * fR * t) * 0.72 + sin(twoPi * fR * 3.98 * t) * 0.20 * overEnv + sin(twoPi * fR * 9.2 * t) * 0.05 * exp(-t * 24.0)
                let mallet = noise.nextSigned() * 0.14 * exp(-t * 85.0)
                sampleL = bodyL + mallet
                sampleR = bodyR + mallet * 0.85

            case .glassBell:
                env = attackEnv * exp(-t * decayRate) * releaseEnv
                let shimmerEnv = exp(-t * (decayRate * 1.45))
                let highEnv = exp(-t * (decayRate * 2.7))
                sampleL = sin(twoPi * fL * t) * 0.62
                    + sin(twoPi * fL * 2.756 * t) * 0.22 * shimmerEnv
                    + sin(twoPi * fL * 5.404 * t) * 0.09 * highEnv
                sampleR = sin(twoPi * fR * t) * 0.62
                    + sin(twoPi * fR * 2.756 * t) * 0.22 * shimmerEnv
                    + sin(twoPi * fR * 5.404 * t) * 0.09 * highEnv

            case .warmPad:
                let norm = min(1.0, t / max(0.05, duration))
                env = sin(Double.pi * norm) * releaseEnv
                let drift = 1.0 + 0.0022 * sin(twoPi * 0.65 * t)
                sampleL = sin(twoPi * fL * drift * t) * 0.66
                    + sin(twoPi * fL * 2.0 * drift * t) * 0.20
                    + sin(twoPi * fL * 3.0 * t) * 0.06
                sampleR = sin(twoPi * fR * drift * t) * 0.66
                    + sin(twoPi * fR * 2.0 * drift * t) * 0.20
                    + sin(twoPi * fR * 3.0 * t) * 0.06

            case .singingBowl:
                env = attackEnv * exp(-t * decayRate) * releaseEnv
                let wobble = 1.0 + 0.06 * sin(twoPi * 3.6 * t)
                sampleL = (sin(twoPi * fL * t) * 0.58
                    + sin(twoPi * (fL * 2.012) * t) * 0.25 * exp(-t * decayRate * 0.7)
                    + sin(twoPi * (fL * 2.985) * t) * 0.11 * exp(-t * decayRate * 1.4)) * wobble
                sampleR = (sin(twoPi * fR * t) * 0.58
                    + sin(twoPi * (fR * 2.012) * t) * 0.25 * exp(-t * decayRate * 0.7)
                    + sin(twoPi * (fR * 2.985) * t) * 0.11 * exp(-t * decayRate * 1.4)) * wobble

            case .harpPluck:
                env = attackEnv * exp(-t * decayRate) * releaseEnv
                let h2 = exp(-t * decayRate * 1.6)
                let h3 = exp(-t * decayRate * 2.8)
                let pluck = noise.nextSigned() * 0.09 * exp(-t * 110.0)
                sampleL = sin(twoPi * fL * t) * 0.64 + sin(twoPi * fL * 2.0 * t) * 0.22 * h2 + sin(twoPi * fL * 3.0 * t) * 0.08 * h3 + pluck
                sampleR = sin(twoPi * fR * t) * 0.64 + sin(twoPi * fR * 2.0 * t) * 0.22 * h2 + sin(twoPi * fR * 3.0 * t) * 0.08 * h3 + pluck * 0.9
            }

            let dynamicCutoff = cutoffHz * (0.42 + 0.58 * exp(-t * decayRate * 0.85))
            let (filteredL, filteredR) = filter.lowPass(left: sampleL, right: sampleR, cutoffHz: dynamicCutoff, sampleRate: sampleRate)

            left[frame] += Float(filteredL * env * amplitude * gainL)
            right[frame] += Float(filteredR * env * amplitude * gainR)
        }
    }

    private func addSoftAirBurst(
        to buffer: AVAudioPCMBuffer,
        start: Double,
        duration: Double,
        amplitude: Double,
        cutoffHz: Double,
        pan: Double = 0.0
    ) {
        guard let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else { return }

        let totalFrames = Int(buffer.frameLength)
        let startFrame = max(0, Int(start * sampleRate))
        let burstFrames = max(1, Int(duration * sampleRate))
        let endFrame = min(totalFrames, startFrame + burstFrames)
        guard startFrame < endFrame else { return }

        let panAngle = (max(-1.0, min(1.0, pan)) + 1.0) * (Double.pi * 0.25)
        let gainL = cos(panAngle)
        let gainR = sin(panAngle)
        var filter = StereoFilterState()
        var noise = DeterministicNoise()

        for frame in startFrame..<endFrame {
            let t = Double(frame - startFrame) / sampleRate
            let p = t / max(0.001, duration)
            let env = sin(Double.pi * min(1.0, p)) * exp(-t * 2.2)
            let rawL = noise.nextSigned()
            let rawR = noise.nextSigned()
            let (fL, fR) = filter.lowPass(left: rawL, right: rawR, cutoffHz: cutoffHz * (0.6 + 0.4 * (1.0 - p)), sampleRate: sampleRate)
            left[frame] += Float(fL * env * amplitude * gainL)
            right[frame] += Float(fR * env * amplitude * gainR)
        }
    }

    private func finalizeBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else { return buffer }

        let count = Int(buffer.frameLength)
        let fadeOutFrames = min(count, Int(0.012 * sampleRate))

        for i in 0..<count {
            var l = tanh(Double(left[i]) * 1.15) * 0.85
            var r = tanh(Double(right[i]) * 1.15) * 0.85
            let remaining = count - i
            if remaining < fadeOutFrames {
                let ramp = Double(remaining) / Double(max(1, fadeOutFrames))
                l *= ramp
                r *= ramp
            }
            left[i] = Float(l)
            right[i] = Float(r)
        }
        return buffer
    }

    // MARK: - Cue Synthesis

    private func synthesizeCue(_ cue: AcousticCue) -> AVAudioPCMBuffer? {
        switch cue {
        case .blink:
            // Soft organic eye-blink double-tap: delicate marimba-water pair matching close/open rhythm.
            guard let buf = makeStereoBuffer(duration: 0.95) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.42, frequency: 659.25, amplitude: 0.44, pan: -0.14, attack: 0.005, decayRate: 11.5, cutoffHz: 2100, detuneHz: 0.25, timbre: .marimba)
            addNote(to: buf, start: 0.115, duration: 0.56, frequency: 783.99, amplitude: 0.52, pan: 0.14, attack: 0.005, decayRate: 9.2, cutoffHz: 2400, detuneHz: 0.30, timbre: .marimba)
            addNote(to: buf, start: 0.115, duration: 0.72, frequency: 1046.50, amplitude: 0.14, pan: 0.0, attack: 0.012, decayRate: 5.5, cutoffHz: 3200, detuneHz: 0.60, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .posture:
            // Rising harmonic fifth chime aligned with the vertical arrow lift.
            guard let buf = makeStereoBuffer(duration: 1.65) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.90, frequency: 293.66, amplitude: 0.38, pan: -0.18, attack: 0.008, decayRate: 4.5, cutoffHz: 1850, timbre: .marimba)
            addNote(to: buf, start: 0.11, duration: 1.10, frequency: 440.00, amplitude: 0.36, pan: 0.0, attack: 0.008, decayRate: 3.6, cutoffHz: 2300, timbre: .marimba)
            addNote(to: buf, start: 0.23, duration: 1.35, frequency: 587.33, amplitude: 0.34, pan: 0.18, attack: 0.010, decayRate: 2.5, cutoffHz: 3100, detuneHz: 0.65, timbre: .glassBell)
            addNote(to: buf, start: 0.28, duration: 1.25, frequency: 880.00, amplitude: 0.14, pan: 0.22, attack: 0.016, decayRate: 2.8, cutoffHz: 3800, detuneHz: 0.80, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .standUp:
            // Uplifting ergonomic Fmaj9 chord rolled gently to invite standing and resetting posture.
            guard let buf = makeStereoBuffer(duration: 2.35) else { return nil }
            let chord: [(t: Double, f: Double, a: Double, pan: Double, timbre: Timbre)] = [
                (0.00, 349.23, 0.34, -0.30, .marimba),
                (0.09, 440.00, 0.30, -0.12, .harpPluck),
                (0.18, 523.25, 0.30, 0.05, .harpPluck),
                (0.28, 659.25, 0.26, 0.22, .glassBell),
                (0.39, 783.99, 0.22, 0.34, .glassBell)
            ]
            for note in chord {
                addNote(to: buf, start: note.t, duration: 1.90 - note.t * 0.4, frequency: note.f, amplitude: note.a, pan: note.pan, attack: 0.010, decayRate: 2.0, cutoffHz: 3200, detuneHz: 0.55, timbre: note.timbre)
            }
            addNote(to: buf, start: 0.05, duration: 2.15, frequency: 174.61, amplitude: 0.24, pan: 0.0, attack: 0.12, decayRate: 1.2, cutoffHz: 900, timbre: .warmPad)
            return finalizeBuffer(buf)

        case .customUnfold:
            // Crystalline upward unfold shimmer aligned with t=0.545s expansion climax.
            guard let buf = makeStereoBuffer(duration: 1.35) else { return nil }
            addSoftAirBurst(to: buf, start: 0.0, duration: 0.26, amplitude: 0.09, cutoffHz: 1800, pan: 0.0)
            addNote(to: buf, start: 0.00, duration: 0.95, frequency: 659.25, amplitude: 0.32, pan: -0.20, attack: 0.008, decayRate: 3.4, cutoffHz: 3400, timbre: .glassBell)
            addNote(to: buf, start: 0.08, duration: 1.05, frequency: 987.77, amplitude: 0.28, pan: 0.08, attack: 0.008, decayRate: 3.0, cutoffHz: 4200, timbre: .glassBell)
            addNote(to: buf, start: 0.17, duration: 1.15, frequency: 1318.51, amplitude: 0.18, pan: 0.25, attack: 0.010, decayRate: 2.6, cutoffHz: 4600, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .customFold:
            // Delicate settling descending glass interval when folding back into a compact orb.
            guard let buf = makeStereoBuffer(duration: 0.85) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.48, frequency: 987.77, amplitude: 0.26, pan: 0.14, attack: 0.006, decayRate: 6.2, cutoffHz: 2900, timbre: .glassBell)
            addNote(to: buf, start: 0.09, duration: 0.65, frequency: 659.25, amplitude: 0.28, pan: -0.14, attack: 0.008, decayRate: 5.0, cutoffHz: 2300, timbre: .marimba)
            return finalizeBuffer(buf)

        case .reminderTicked:
            // Crisp satisfying crystalline check-off chime (G5 -> D6 with gentle sparkle).
            guard let buf = makeStereoBuffer(duration: 1.20) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.65, frequency: 783.99, amplitude: 0.36, pan: -0.12, attack: 0.004, decayRate: 5.2, cutoffHz: 3900, timbre: .glassBell)
            addNote(to: buf, start: 0.085, duration: 1.05, frequency: 1174.66, amplitude: 0.34, pan: 0.15, attack: 0.005, decayRate: 3.1, cutoffHz: 4600, detuneHz: 0.70, timbre: .glassBell)
            addNote(to: buf, start: 0.12, duration: 0.90, frequency: 1567.98, amplitude: 0.12, pan: 0.28, attack: 0.010, decayRate: 3.8, cutoffHz: 5000, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .holdOrbTap:
            // Tactile frosted-glass orb tap: tiny crystalline ping over a soft muted wood body.
            guard let buf = makeStereoBuffer(duration: 0.34) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.18, frequency: 420.0, amplitude: 0.30, pan: 0.0, attack: 0.003, decayRate: 24.0, cutoffHz: 1400, timbre: .marimba)
            addNote(to: buf, start: 0.00, duration: 0.28, frequency: 1180.0, amplitude: 0.24, pan: 0.06, attack: 0.002, decayRate: 14.5, cutoffHz: 3600, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .preBreakWarning:
            // Warm slow breathing swell signaling an approaching break without startling.
            guard let buf = makeStereoBuffer(duration: 1.50) else { return nil }
            addNote(to: buf, start: 0.00, duration: 1.45, frequency: 261.63, amplitude: 0.26, pan: -0.15, attack: 0.22, decayRate: 1.5, cutoffHz: 1200, timbre: .warmPad)
            addNote(to: buf, start: 0.08, duration: 1.38, frequency: 392.00, amplitude: 0.24, pan: 0.15, attack: 0.25, decayRate: 1.5, cutoffHz: 1650, timbre: .warmPad)
            addNote(to: buf, start: 0.18, duration: 1.25, frequency: 523.25, amplitude: 0.14, pan: 0.0, attack: 0.15, decayRate: 2.2, cutoffHz: 2200, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .breakStart:
            // Warm sanctuary chord (Cmaj9 resonance + subtle singing-bowl warmth).
            guard let buf = makeStereoBuffer(duration: 2.75) else { return nil }
            addNote(to: buf, start: 0.00, duration: 2.65, frequency: 196.00, amplitude: 0.34, pan: -0.10, attack: 0.04, decayRate: 1.15, cutoffHz: 1250, timbre: .singingBowl)
            addNote(to: buf, start: 0.05, duration: 2.55, frequency: 261.63, amplitude: 0.30, pan: 0.10, attack: 0.03, decayRate: 1.35, cutoffHz: 1600, timbre: .singingBowl)
            addNote(to: buf, start: 0.14, duration: 2.30, frequency: 392.00, amplitude: 0.22, pan: -0.22, attack: 0.015, decayRate: 1.85, cutoffHz: 2400, timbre: .harpPluck)
            addNote(to: buf, start: 0.26, duration: 2.15, frequency: 493.88, amplitude: 0.18, pan: 0.20, attack: 0.015, decayRate: 2.0, cutoffHz: 2900, timbre: .glassBell)
            addNote(to: buf, start: 0.40, duration: 2.05, frequency: 587.33, amplitude: 0.14, pan: 0.28, attack: 0.02, decayRate: 2.1, cutoffHz: 3200, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .breakEnd:
            // Clear luminous return progression inviting calm focus back.
            guard let buf = makeStereoBuffer(duration: 2.00) else { return nil }
            addNote(to: buf, start: 0.00, duration: 1.40, frequency: 392.00, amplitude: 0.30, pan: -0.24, attack: 0.008, decayRate: 2.6, cutoffHz: 2600, timbre: .harpPluck)
            addNote(to: buf, start: 0.11, duration: 1.50, frequency: 523.25, amplitude: 0.32, pan: -0.04, attack: 0.008, decayRate: 2.3, cutoffHz: 3100, timbre: .glassBell)
            addNote(to: buf, start: 0.22, duration: 1.65, frequency: 587.33, amplitude: 0.26, pan: 0.14, attack: 0.010, decayRate: 2.1, cutoffHz: 3500, timbre: .glassBell)
            addNote(to: buf, start: 0.35, duration: 1.60, frequency: 783.99, amplitude: 0.24, pan: 0.28, attack: 0.010, decayRate: 1.85, cutoffHz: 4000, detuneHz: 0.75, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .onboarding1:
            return synthesizeOnboardingBeatSequence(
                beats: cue.rawBeatTimestamps,
                notes: [392.00, 440.00, 523.25, 587.33, 659.25, 783.99, 1046.50],
                padFreq: 196.00,
                timbre: .marimba
            )

        case .onboarding2:
            return synthesizeOnboardingBeatSequence(
                beats: cue.rawBeatTimestamps,
                notes: [349.23, 440.00, 493.88, 523.25, 659.25, 698.46, 783.99, 987.77, 1046.50],
                padFreq: 174.61,
                timbre: .glassBell
            )

        case .onboarding3:
            return synthesizeOnboardingBeatSequence(
                beats: cue.rawBeatTimestamps,
                notes: [392.00, 493.88, 587.33, 659.25, 739.99, 783.99, 987.77, 1174.66, 987.77],
                padFreq: 246.94,
                timbre: .harpPluck
            )

        case .onboarding4:
            return synthesizeOnboardingBeatSequence(
                beats: cue.rawBeatTimestamps,
                notes: [523.25, 587.33, 659.25, 783.99, 987.77, 1046.50, 1174.66, 1318.51, 1567.98],
                padFreq: 261.63,
                timbre: .glassBell
            )

        case .poof:
            guard let buf = makeStereoBuffer(duration: 0.36) else { return nil }
            addSoftAirBurst(to: buf, start: 0.0, duration: 0.30, amplitude: 0.36, cutoffHz: 2400, pan: 0.0)
            addNote(to: buf, start: 0.0, duration: 0.22, frequency: 260.0, amplitude: 0.14, pan: 0.0, attack: 0.004, decayRate: 18.0, cutoffHz: 1100, timbre: .marimba)
            return finalizeBuffer(buf)
        }
    }

    private func synthesizeOnboardingBeatSequence(
        beats: [TimeInterval],
        notes: [Double],
        padFreq: Double,
        timbre: Timbre
    ) -> AVAudioPCMBuffer? {
        let totalDuration = (beats.last ?? 1.5) + 0.85
        guard let buf = makeStereoBuffer(duration: totalDuration) else { return nil }

        addNote(to: buf, start: 0.0, duration: totalDuration - 0.1, frequency: padFreq, amplitude: 0.18, pan: 0.0, attack: 0.18, decayRate: 0.9, cutoffHz: 950, timbre: .warmPad)

        for (index, time) in beats.enumerated() {
            let freq = notes[index % notes.count]
            let pan = Double(index % 5 - 2) * 0.16
            let accent = (index == 0 || index == beats.count - 1) ? 0.34 : 0.22
            addNote(
                to: buf,
                start: time,
                duration: 0.72,
                frequency: freq,
                amplitude: accent,
                pan: pan,
                attack: 0.006,
                decayRate: index == beats.count - 1 ? 2.4 : 4.8,
                cutoffHz: 3400,
                detuneHz: 0.50,
                timbre: timbre
            )
        }
        return finalizeBuffer(buf)
    }

    // MARK: - SoundChoice Organic Synthesis

    private func synthesizeChoice(_ choice: SoundChoice) -> AVAudioPCMBuffer? {
        switch choice {
        case .none:
            return nil

        case .softChime:
            guard let buf = makeStereoBuffer(duration: 1.85) else { return nil }
            addNote(to: buf, start: 0.00, duration: 1.70, frequency: 523.25, amplitude: 0.36, pan: -0.14, attack: 0.010, decayRate: 2.3, cutoffHz: 2600, timbre: .glassBell)
            addNote(to: buf, start: 0.07, duration: 1.65, frequency: 659.25, amplitude: 0.28, pan: 0.14, attack: 0.012, decayRate: 2.2, cutoffHz: 2900, timbre: .glassBell)
            addNote(to: buf, start: 0.14, duration: 1.50, frequency: 1046.50, amplitude: 0.14, pan: 0.22, attack: 0.015, decayRate: 2.8, cutoffHz: 3600, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .crystalReturn:
            return synthesizeCue(.breakEnd)

        case .singingBowl:
            guard let buf = makeStereoBuffer(duration: 2.80) else { return nil }
            addNote(to: buf, start: 0.00, duration: 2.75, frequency: 256.00, amplitude: 0.48, pan: -0.08, attack: 0.055, decayRate: 1.05, cutoffHz: 1550, detuneHz: 0.90, timbre: .singingBowl)
            addNote(to: buf, start: 0.02, duration: 2.65, frequency: 384.00, amplitude: 0.20, pan: 0.16, attack: 0.075, decayRate: 1.25, cutoffHz: 2100, detuneHz: 0.65, timbre: .singingBowl)
            return finalizeBuffer(buf)

        case .waterDrop:
            guard let buf = makeStereoBuffer(duration: 0.78) else { return nil }
            guard let left = buf.floatChannelData?[0], let right = buf.floatChannelData?[1] else { return nil }
            let frames = Int(buf.frameLength)
            let twoPi = 2.0 * Double.pi
            var phase = 0.0
            var filter = StereoFilterState()
            for i in 0..<frames {
                let t = Double(i) / sampleRate
                let attack = min(1.0, t / 0.006)
                let env = attack * exp(-t * 7.8)
                let freq = 420.0 + 540.0 * (1.0 - exp(-t * 14.5))
                phase += twoPi * freq / sampleRate
                let raw = sin(phase) * 0.56 + sin(phase * 2.0) * 0.10 * exp(-t * 18.0)
                let (l, r) = filter.lowPass(left: raw, right: raw, cutoffHz: 2400, sampleRate: sampleRate)
                left[i] = Float(l * env * 0.85)
                right[i] = Float(r * env * 0.85)
            }
            return finalizeBuffer(buf)

        case .woodTap:
            guard let buf = makeStereoBuffer(duration: 0.50) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.36, frequency: 360.0, amplitude: 0.56, pan: -0.06, attack: 0.003, decayRate: 15.0, cutoffHz: 1650, timbre: .marimba)
            addNote(to: buf, start: 0.08, duration: 0.32, frequency: 480.0, amplitude: 0.24, pan: 0.08, attack: 0.003, decayRate: 18.0, cutoffHz: 1800, timbre: .marimba)
            return finalizeBuffer(buf)

        case .windBreeze:
            guard let buf = makeStereoBuffer(duration: 2.15) else { return nil }
            addSoftAirBurst(to: buf, start: 0.0, duration: 2.0, amplitude: 0.20, cutoffHz: 1150, pan: -0.10)
            addNote(to: buf, start: 0.05, duration: 2.0, frequency: 329.63, amplitude: 0.22, pan: -0.22, attack: 0.30, decayRate: 1.0, cutoffHz: 1500, timbre: .warmPad)
            addNote(to: buf, start: 0.20, duration: 1.85, frequency: 493.88, amplitude: 0.18, pan: 0.22, attack: 0.35, decayRate: 1.1, cutoffHz: 1800, timbre: .warmPad)
            return finalizeBuffer(buf)

        case .morningHarp:
            guard let buf = makeStereoBuffer(duration: 2.05) else { return nil }
            let arp: [(Double, Double, Double)] = [
                (0.00, 392.00, -0.32),
                (0.11, 493.88, -0.12),
                (0.22, 587.33, 0.10),
                (0.34, 783.99, 0.30)
            ]
            for (t, f, pan) in arp {
                addNote(to: buf, start: t, duration: 1.55, frequency: f, amplitude: 0.32, pan: pan, attack: 0.008, decayRate: 2.2, cutoffHz: 3200, timbre: .harpPluck)
            }
            return finalizeBuffer(buf)

        case .zenGong:
            guard let buf = makeStereoBuffer(duration: 2.90) else { return nil }
            addNote(to: buf, start: 0.00, duration: 2.85, frequency: 174.61, amplitude: 0.48, pan: 0.0, attack: 0.035, decayRate: 0.95, cutoffHz: 1100, detuneHz: 0.70, timbre: .singingBowl)
            addNote(to: buf, start: 0.04, duration: 2.60, frequency: 261.63, amplitude: 0.24, pan: -0.16, attack: 0.05, decayRate: 1.15, cutoffHz: 1450, timbre: .singingBowl)
            addNote(to: buf, start: 0.08, duration: 2.40, frequency: 392.00, amplitude: 0.14, pan: 0.16, attack: 0.06, decayRate: 1.4, cutoffHz: 1950, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .glassPing:
            guard let buf = makeStereoBuffer(duration: 0.90) else { return nil }
            addNote(to: buf, start: 0.00, duration: 0.85, frequency: 1046.50, amplitude: 0.34, pan: 0.06, attack: 0.004, decayRate: 6.0, cutoffHz: 3900, timbre: .glassBell)
            addNote(to: buf, start: 0.01, duration: 0.65, frequency: 1567.98, amplitude: 0.12, pan: -0.10, attack: 0.006, decayRate: 8.5, cutoffHz: 4400, timbre: .glassBell)
            return finalizeBuffer(buf)

        case .gentlePulse:
            guard let buf = makeStereoBuffer(duration: 1.15) else { return nil }
            addNote(to: buf, start: 0.00, duration: 1.10, frequency: 440.00, amplitude: 0.26, pan: -0.12, attack: 0.18, decayRate: 1.6, cutoffHz: 1500, timbre: .warmPad)
            addNote(to: buf, start: 0.06, duration: 1.04, frequency: 659.25, amplitude: 0.16, pan: 0.12, attack: 0.20, decayRate: 1.8, cutoffHz: 1900, timbre: .warmPad)
            return finalizeBuffer(buf)
        }
    }
}
