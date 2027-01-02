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
/// Replaces harsh sine beeps with warm filtered marimba, glass bell, singing-bowl, and harmonic synthesis,
/// and recovers cleanly from hardware/audio-route configuration changes.
public final class SoundEngine: @unchecked Sendable {
    public static let shared = SoundEngine()

    private struct BufferCacheKey: Hashable {
        let key: String
        let sampleRate: Double
    }

    private let audioQueue = DispatchQueue(label: "com.lovgeb.Standoo.soundEngine", qos: .userInteractive)
    private let stateLock = NSLock()

    private let engine = AVAudioEngine()
    private let voiceCount = 3
    private var voices: [AVAudioPlayerNode] = []
    private var previewVoice: AVAudioPlayerNode?
    private var nextVoiceIndex: Int = 0
    private var activeVoicePlayCount: Int = 0
    private var isNodesAttached = false
    private var needsGraphReconnect = false

    private let sampleRate: Double = 48_000
    private let idleStopDelaySeconds: TimeInterval = 30.0
    private let maxCustomCachedBuffers: Int = 16
    private let format: AVAudioFormat
    private var bufferCache: [BufferCacheKey: AVAudioPCMBuffer] = [:]
    private var customBufferKeyOrder: [BufferCacheKey] = []

    private var stopWorkItem: DispatchWorkItem?
    private var scheduledWorkItems: [DispatchWorkItem] = []
    private var playbackToken: Int = 0
    private var configObserver: NSObjectProtocol?

    private let screenCaptureGate = ScreenCaptureMuteGate()

    public var muteNonCriticalDuringScreenRecording: Bool {
        get {
            screenCaptureGate.muteNonCriticalDuringScreenRecording
        }
        set {
            screenCaptureGate.muteNonCriticalDuringScreenRecording = newValue
        }
    }

    public var isScreenCaptureActive: Bool {
        screenCaptureGate.isScreenCaptureActive
    }

    private init() {
        let stereoFormat =
            AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)
            ?? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
        self.format = stereoFormat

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

    public func setScreenCaptureActive(_ active: Bool) {
        screenCaptureGate.setScreenCaptureActive(active)
    }

    public func shouldMute(_ cue: AcousticCue) -> Bool {
        screenCaptureGate.shouldMute(isWellnessCue: cue.isWellnessCue)
    }

    public func shouldMute(_ choice: SoundChoice, isWellnessCue: Bool = false) -> Bool {
        screenCaptureGate.shouldMute(choice, isWellnessCue: isWellnessCue)
    }

    /// Preserved backward-compatible API for playing user-selected break/reminder tones.
    public func play(_ choice: SoundChoice, volume: Double = 0.65, isPreview: Bool = false) {
        play(choice, volume: volume, isWellnessCue: false, syncDelay: 0.0, isPreview: isPreview)
    }

    /// Enhanced SoundChoice playback supporting wellness screen-capture muting, preview bypass, and phase-lock delay.
    public func play(
        _ choice: SoundChoice,
        volume: Double = 0.65,
        isWellnessCue: Bool,
        syncDelay: TimeInterval = 0.0,
        isPreview: Bool = false
    ) {
        guard choice != .none else { return }
        guard isPreview || !shouldMute(choice, isWellnessCue: isWellnessCue) else { return }

        let clampedVol = Float(max(0.0, min(1.0, volume)))
        guard clampedVol > 0.001 else { return }

        let token = currentToken()
        let safeDelay = max(0.0, syncDelay)

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard isPreview || !self.shouldMute(choice, isWellnessCue: isWellnessCue) else { return }
            let buffer = self.resolveBuffer(for: choice)
            guard let buffer else { return }
            self.scheduleOnVoice(buffer: buffer, volume: clampedVol, token: token, isPreview: isPreview, onComplete: nil)
        }

        enqueue(work: work, delay: safeDelay)
    }

    public func invalidateCustomBuffer(id: String) {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            let cacheKey = BufferCacheKey(key: "custom.\(id)", sampleRate: self.sampleRate)
            self.bufferCache.removeValue(forKey: cacheKey)
            self.customBufferKeyOrder.removeAll { $0 == cacheKey }
        }
    }

    /// Plays a phase-locked `AcousticCue` with optional visual beat callbacks and completion handler.
    public func playCue(
        _ cue: AcousticCue,
        volume: Double = 0.65,
        respectsSyncDelay: Bool = true,
        isPreview: Bool = false,
        onBeat: ((Int) -> Void)? = nil,
        onComplete: (() -> Void)? = nil
    ) {
        guard isPreview || !shouldMute(cue) else {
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
            guard isPreview || !self.shouldMute(cue) else {
                if let onComplete {
                    DispatchQueue.main.async(execute: onComplete)
                }
                return
            }
            let buffer = self.cachedOrSynthesize(key: cacheKey) {
                SoundSynthesizer.synthesizeCue(cue, format: self.format, sampleRate: self.sampleRate)
            }
            guard let buffer else {
                if let onComplete {
                    DispatchQueue.main.async(execute: onComplete)
                }
                return
            }
            self.scheduleOnVoice(buffer: buffer, volume: clampedVol, token: token, isPreview: isPreview, onComplete: onComplete)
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
            if let preview = self.previewVoice, preview.isPlaying {
                preview.stop()
            }
            self.activeVoicePlayCount = 0
            if self.engine.isRunning {
                self.engine.stop()
            }
        }
    }

    // MARK: - Scheduling & Hardened Lazy Lifecycle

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

    private func resolveBuffer(for choice: SoundChoice) -> AVAudioPCMBuffer? {
        if case .custom(let id) = choice {
            let cacheKey = BufferCacheKey(key: "custom.\(id)", sampleRate: sampleRate)
            if let existing = bufferCache[cacheKey] {
                return existing
            }
            if let loaded = loadCustomAudioBuffer(id: id) {
                cacheCustomBuffer(loaded, forKey: cacheKey)
                return loaded
            }
            // Fall back to softChime without caching a broken custom entry.
            return cachedOrSynthesize(key: "choice.softChime") {
                SoundSynthesizer.synthesizeChoice(.softChime, format: self.format, sampleRate: self.sampleRate)
            }
        }

        let cacheKey = "choice.\(choice.rawValue)"
        return cachedOrSynthesize(key: cacheKey) {
            SoundSynthesizer.synthesizeChoice(choice, format: self.format, sampleRate: self.sampleRate)
        }
    }

    private func cacheCustomBuffer(_ buffer: AVAudioPCMBuffer, forKey key: BufferCacheKey) {
        bufferCache[key] = buffer
        customBufferKeyOrder.removeAll { $0 == key }
        customBufferKeyOrder.append(key)
        while customBufferKeyOrder.count > maxCustomCachedBuffers {
            let evicted = customBufferKeyOrder.removeFirst()
            bufferCache.removeValue(forKey: evicted)
        }
    }

    private func loadCustomAudioBuffer(id: String) -> AVAudioPCMBuffer? {
        guard let fileURL = CustomSoundLibrary.shared.fileURL(for: id),
            let audioFile = try? AVAudioFile(forReading: fileURL)
        else {
            return nil
        }

        let sourceFormat = audioFile.processingFormat
        guard sourceFormat.sampleRate > 0, audioFile.length > 0 else {
            return nil
        }

        let maxSeconds = CustomSoundLibrary.maxDurationSeconds
        let duration = Double(audioFile.length) / sourceFormat.sampleRate
        guard duration.isFinite, duration > 0, duration <= maxSeconds else {
            return nil
        }

        let maxInputFrames = AVAudioFrameCount(
            min(Int64(audioFile.length), Int64(ceil(maxSeconds * sourceFormat.sampleRate)))
        )
        guard maxInputFrames > 0,
            let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: maxInputFrames)
        else {
            return nil
        }

        do {
            try audioFile.read(into: sourceBuffer, frameCount: maxInputFrames)
        } catch {
            return nil
        }
        guard sourceBuffer.frameLength > 0 else { return nil }

        if sourceFormat == format {
            return sourceBuffer
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: format) else {
            return nil
        }

        let ratio = format.sampleRate / sourceFormat.sampleRate
        let maxOutputFrames = AVAudioFrameCount(ceil(maxSeconds * format.sampleRate)) + 1024
        let estimatedFrames = AVAudioFrameCount(ceil(Double(sourceBuffer.frameLength) * ratio)) + 1024
        let outputCapacity = min(maxOutputFrames, max(1, estimatedFrames))
        guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outputCapacity) else {
            return nil
        }

        var providedInput = false
        var conversionError: NSError?
        let status = converter.convert(to: convertedBuffer, error: &conversionError) { _, outStatus in
            if providedInput {
                outStatus.pointee = .endOfStream
                return nil
            }
            providedInput = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }

        guard conversionError == nil, status != .error, convertedBuffer.frameLength > 0 else {
            return nil
        }
        return convertedBuffer
    }

    private func cachedOrSynthesize(key: String, builder: () -> AVAudioPCMBuffer?) -> AVAudioPCMBuffer? {
        let cacheKey = BufferCacheKey(key: key, sampleRate: sampleRate)
        if let existing = bufferCache[cacheKey] {
            return existing
        }
        guard let created = builder() else { return nil }
        bufferCache[cacheKey] = created
        return created
    }

    private func handleConfigurationChange() {
        stateLock.lock()
        stopWorkItem?.cancel()
        stopWorkItem = nil
        stateLock.unlock()

        for voice in voices where voice.isPlaying {
            voice.stop()
        }
        if let preview = previewVoice, preview.isPlaying {
            preview.stop()
        }
        activeVoicePlayCount = 0
        if engine.isRunning {
            engine.stop()
        }
        needsGraphReconnect = true
    }

    private func connectGraphIfNeeded() {
        if !isNodesAttached {
            voices = (0..<voiceCount).map { _ in AVAudioPlayerNode() }
            for voice in voices {
                engine.attach(voice)
            }
            let preview = AVAudioPlayerNode()
            previewVoice = preview
            engine.attach(preview)
            isNodesAttached = true
            needsGraphReconnect = true
        }
        if needsGraphReconnect {
            for voice in voices {
                engine.disconnectNodeOutput(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: format)
            }
            if let preview = previewVoice {
                engine.disconnectNodeOutput(preview)
                engine.connect(preview, to: engine.mainMixerNode, format: format)
            }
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
            for voice in voices where voice.isPlaying {
                voice.stop()
            }
            if let preview = previewVoice, preview.isPlaying {
                preview.stop()
            }
            activeVoicePlayCount = 0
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

    private func scheduleOnVoice(
        buffer: AVAudioPCMBuffer,
        volume: Float,
        token: Int,
        isPreview: Bool = false,
        onComplete: (() -> Void)?
    ) {
        guard token == currentToken() else { return }

        stateLock.lock()
        stopWorkItem?.cancel()
        stopWorkItem = nil
        stateLock.unlock()

        guard ensureEngineRunning(), !voices.isEmpty else {
            if let onComplete, token == currentToken() {
                DispatchQueue.main.async(execute: onComplete)
            }
            return
        }

        let voice: AVAudioPlayerNode
        if isPreview, let preview = previewVoice {
            voice = preview
        } else {
            voice = voices[nextVoiceIndex]
            nextVoiceIndex = (nextVoiceIndex + 1) % voices.count
        }

        voice.volume = volume
        if voice.isPlaying {
            voice.stop()
        }

        activeVoicePlayCount += 1
        voice.scheduleBuffer(
            buffer,
            at: nil,
            options: [],
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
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
            guard self.activeVoicePlayCount == 0, self.engine.isRunning else { return }
            let anyPlaying = self.voices.contains { $0.isPlaying } || (self.previewVoice?.isPlaying ?? false)
            if !anyPlaying {
                self.engine.stop()
            }
        }

        stateLock.lock()
        stopWorkItem?.cancel()
        stopWorkItem = work
        stateLock.unlock()

        audioQueue.asyncAfter(deadline: .now() + idleStopDelaySeconds, execute: work)
    }
}

// MARK: - Stereo 48kHz Organic DSP Synthesizer

private enum SoundSynthesizer {
    struct StereoFilterState {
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

    struct DeterministicNoise {
        private var state: UInt64 = 0x51A7_D00C_1234_5678

        mutating func nextSigned() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let shifted = (state >> 33) & 0x7FFF_FFFF
            return (Double(shifted) / Double(0x3FFF_FFFF)) - 1.0
        }
    }

    enum Timbre {
        case marimba
        case glassBell
        case warmPad
        case singingBowl
        case harpPluck
    }

    struct NoteSpec {
        let start: Double
        let duration: Double
        let frequency: Double
        let amplitude: Double
        var pan: Double = 0.0
        var attack: Double = 0.008
        var decayRate: Double = 3.2
        var cutoffHz: Double = 2800.0
        var detuneHz: Double = 0.45
        let timbre: Timbre
    }

    static func makeStereoBuffer(duration: Double, format: AVAudioFormat, sampleRate: Double) -> AVAudioPCMBuffer? {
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

    static func addNote(to buffer: AVAudioPCMBuffer, _ spec: NoteSpec, sampleRate: Double) {
        guard let left = buffer.floatChannelData?[0],
            let right = buffer.floatChannelData?[1]
        else { return }

        let totalFrames = Int(buffer.frameLength)
        let startFrame = max(0, Int(spec.start * sampleRate))
        let noteFrames = max(1, Int(spec.duration * sampleRate))
        let endFrame = min(totalFrames, startFrame + noteFrames)
        guard startFrame < endFrame else { return }

        let twoPi = 2.0 * Double.pi
        let panAngle = (max(-1.0, min(1.0, spec.pan)) + 1.0) * (Double.pi * 0.25)
        let gainL = cos(panAngle)
        let gainR = sin(panAngle)
        let releaseFrames = max(1, min(noteFrames / 4, Int(0.06 * sampleRate)))
        var filter = StereoFilterState()
        var noise = DeterministicNoise()

        for frame in startFrame..<endFrame {
            let t = Double(frame - startFrame) / sampleRate
            let attackEnv =
                spec.attack > 0
                ? min(1.0, 0.5 - 0.5 * cos(Double.pi * min(1.0, t / spec.attack)))
                : 1.0
            let framesLeft = endFrame - frame
            let releaseEnv = framesLeft < releaseFrames ? Double(framesLeft) / Double(releaseFrames) : 1.0
            let fL = spec.frequency - spec.detuneHz * 0.5
            let fR = spec.frequency + spec.detuneHz * 0.5
            let env: Double
            let sampleL: Double
            let sampleR: Double

            switch spec.timbre {
            case .marimba:
                env = attackEnv * exp(-t * spec.decayRate) * releaseEnv
                let overEnv = exp(-t * (spec.decayRate * 3.1))
                let sparkle = exp(-t * 24.0)
                let mallet = noise.nextSigned() * 0.14 * exp(-t * 85.0)
                sampleL = sin(twoPi * fL * t) * 0.72 + sin(twoPi * fL * 3.98 * t) * 0.20 * overEnv + sin(twoPi * fL * 9.2 * t) * 0.05 * sparkle + mallet
                sampleR = sin(twoPi * fR * t) * 0.72 + sin(twoPi * fR * 3.98 * t) * 0.20 * overEnv + sin(twoPi * fR * 9.2 * t) * 0.05 * sparkle + mallet * 0.85
            case .glassBell:
                env = attackEnv * exp(-t * spec.decayRate) * releaseEnv
                let sEnv = exp(-t * (spec.decayRate * 1.45))
                let hEnv = exp(-t * (spec.decayRate * 2.7))
                sampleL = sin(twoPi * fL * t) * 0.62 + sin(twoPi * fL * 2.756 * t) * 0.22 * sEnv + sin(twoPi * fL * 5.404 * t) * 0.09 * hEnv
                sampleR = sin(twoPi * fR * t) * 0.62 + sin(twoPi * fR * 2.756 * t) * 0.22 * sEnv + sin(twoPi * fR * 5.404 * t) * 0.09 * hEnv
            case .warmPad:
                env = sin(Double.pi * min(1.0, t / max(0.05, spec.duration))) * releaseEnv
                let drift = 1.0 + 0.0022 * sin(twoPi * 0.65 * t)
                sampleL = sin(twoPi * fL * drift * t) * 0.66 + sin(twoPi * fL * 2.0 * drift * t) * 0.20 + sin(twoPi * fL * 3.0 * t) * 0.06
                sampleR = sin(twoPi * fR * drift * t) * 0.66 + sin(twoPi * fR * 2.0 * drift * t) * 0.20 + sin(twoPi * fR * 3.0 * t) * 0.06
            case .singingBowl:
                env = attackEnv * exp(-t * spec.decayRate) * releaseEnv
                let wobble = 1.0 + 0.06 * sin(twoPi * 3.6 * t)
                let h2 = exp(-t * spec.decayRate * 0.7)
                let h3 = exp(-t * spec.decayRate * 1.4)
                sampleL = (sin(twoPi * fL * t) * 0.58 + sin(twoPi * fL * 2.012 * t) * 0.25 * h2 + sin(twoPi * fL * 2.985 * t) * 0.11 * h3) * wobble
                sampleR = (sin(twoPi * fR * t) * 0.58 + sin(twoPi * fR * 2.012 * t) * 0.25 * h2 + sin(twoPi * fR * 2.985 * t) * 0.11 * h3) * wobble
            case .harpPluck:
                env = attackEnv * exp(-t * spec.decayRate) * releaseEnv
                let h2 = exp(-t * spec.decayRate * 1.6)
                let h3 = exp(-t * spec.decayRate * 2.8)
                let pluck = noise.nextSigned() * 0.09 * exp(-t * 110.0)
                sampleL = sin(twoPi * fL * t) * 0.64 + sin(twoPi * fL * 2.0 * t) * 0.22 * h2 + sin(twoPi * fL * 3.0 * t) * 0.08 * h3 + pluck
                sampleR = sin(twoPi * fR * t) * 0.64 + sin(twoPi * fR * 2.0 * t) * 0.22 * h2 + sin(twoPi * fR * 3.0 * t) * 0.08 * h3 + pluck * 0.9
            }

            let cutoff = spec.cutoffHz * (0.42 + 0.58 * exp(-t * spec.decayRate * 0.85))
            let (filteredL, filteredR) = filter.lowPass(left: sampleL, right: sampleR, cutoffHz: cutoff, sampleRate: sampleRate)
            left[frame] += Float(filteredL * env * spec.amplitude * gainL)
            right[frame] += Float(filteredR * env * spec.amplitude * gainR)
        }
    }

    static func addSoftAirBurst(
        to buffer: AVAudioPCMBuffer,
        start: Double,
        duration: Double,
        amplitude: Double,
        cutoffHz: Double,
        sampleRate: Double,
        pan: Double = 0.0
    ) {
        guard let left = buffer.floatChannelData?[0],
            let right = buffer.floatChannelData?[1]
        else { return }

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
            let (fL, fR) = filter.lowPass(
                left: noise.nextSigned(),
                right: noise.nextSigned(),
                cutoffHz: cutoffHz * (0.6 + 0.4 * (1.0 - p)),
                sampleRate: sampleRate
            )
            left[frame] += Float(fL * env * amplitude * gainL)
            right[frame] += Float(fR * env * amplitude * gainR)
        }
    }

    static func finalizeBuffer(_ buffer: AVAudioPCMBuffer, sampleRate: Double) -> AVAudioPCMBuffer {
        guard let left = buffer.floatChannelData?[0],
            let right = buffer.floatChannelData?[1]
        else { return buffer }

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

    struct AirBurstSpec {
        let start: Double
        let duration: Double
        let amplitude: Double
        let cutoffHz: Double
        var pan: Double = 0.0
    }

    struct ChordTone {
        let start: Double
        let frequency: Double
        let amplitude: Double
        let pan: Double
        let timbre: Timbre
    }

    private static func render(
        duration: Double,
        notes: [NoteSpec],
        airBurst: AirBurstSpec? = nil,
        format: AVAudioFormat,
        sampleRate: Double
    ) -> AVAudioPCMBuffer? {
        guard let buf = makeStereoBuffer(duration: duration, format: format, sampleRate: sampleRate) else { return nil }
        if let burst = airBurst {
            addSoftAirBurst(
                to: buf, start: burst.start, duration: burst.duration,
                amplitude: burst.amplitude, cutoffHz: burst.cutoffHz, sampleRate: sampleRate, pan: burst.pan
            )
        }
        for spec in notes {
            addNote(to: buf, spec, sampleRate: sampleRate)
        }
        return finalizeBuffer(buf, sampleRate: sampleRate)
    }

    static func synthesizeCue(_ cue: AcousticCue, format: AVAudioFormat, sampleRate: Double) -> AVAudioPCMBuffer? {
        switch cue {
        case .blink:
            return render(
                duration: 0.95,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 0.42, frequency: 659.25, amplitude: 0.44, pan: -0.14,
                        attack: 0.005, decayRate: 11.5, cutoffHz: 2100, detuneHz: 0.25, timbre: .marimba),
                    NoteSpec(
                        start: 0.115, duration: 0.56, frequency: 783.99, amplitude: 0.52, pan: 0.14,
                        attack: 0.005, decayRate: 9.2, cutoffHz: 2400, detuneHz: 0.30, timbre: .marimba),
                    NoteSpec(
                        start: 0.115, duration: 0.72, frequency: 1046.50, amplitude: 0.14,
                        attack: 0.012, decayRate: 5.5, cutoffHz: 3200, detuneHz: 0.60, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .posture:
            return render(
                duration: 1.65,
                notes: [
                    NoteSpec(start: 0.00, duration: 0.90, frequency: 293.66, amplitude: 0.38, pan: -0.18, decayRate: 4.5, cutoffHz: 1850, timbre: .marimba),
                    NoteSpec(start: 0.11, duration: 1.10, frequency: 440.00, amplitude: 0.36, decayRate: 3.6, cutoffHz: 2300, timbre: .marimba),
                    NoteSpec(
                        start: 0.23, duration: 1.35, frequency: 587.33, amplitude: 0.34, pan: 0.18,
                        attack: 0.010, decayRate: 2.5, cutoffHz: 3100, detuneHz: 0.65, timbre: .glassBell),
                    NoteSpec(
                        start: 0.28, duration: 1.25, frequency: 880.00, amplitude: 0.14, pan: 0.22,
                        attack: 0.016, decayRate: 2.8, cutoffHz: 3800, detuneHz: 0.80, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .standUp:
            let chord: [ChordTone] = [
                ChordTone(start: 0.00, frequency: 349.23, amplitude: 0.34, pan: -0.30, timbre: .marimba),
                ChordTone(start: 0.09, frequency: 440.00, amplitude: 0.30, pan: -0.12, timbre: .harpPluck),
                ChordTone(start: 0.18, frequency: 523.25, amplitude: 0.30, pan: 0.05, timbre: .harpPluck),
                ChordTone(start: 0.28, frequency: 659.25, amplitude: 0.26, pan: 0.22, timbre: .glassBell),
                ChordTone(start: 0.39, frequency: 783.99, amplitude: 0.22, pan: 0.34, timbre: .glassBell)
            ]
            var notes = chord.map {
                NoteSpec(
                    start: $0.start, duration: 1.90 - $0.start * 0.4, frequency: $0.frequency, amplitude: $0.amplitude, pan: $0.pan,
                    attack: 0.010, decayRate: 2.0, cutoffHz: 3200, detuneHz: 0.55, timbre: $0.timbre)
            }
            notes.append(
                NoteSpec(
                    start: 0.05, duration: 2.15, frequency: 174.61, amplitude: 0.24,
                    attack: 0.12, decayRate: 1.2, cutoffHz: 900, timbre: .warmPad))
            return render(duration: 2.35, notes: notes, format: format, sampleRate: sampleRate)
        case .customUnfold:
            return render(
                duration: 1.35,
                notes: [
                    NoteSpec(start: 0.00, duration: 0.95, frequency: 659.25, amplitude: 0.32, pan: -0.20, decayRate: 3.4, cutoffHz: 3400, timbre: .glassBell),
                    NoteSpec(start: 0.08, duration: 1.05, frequency: 987.77, amplitude: 0.28, pan: 0.08, decayRate: 3.0, cutoffHz: 4200, timbre: .glassBell),
                    NoteSpec(
                        start: 0.17, duration: 1.15, frequency: 1318.51, amplitude: 0.18, pan: 0.25,
                        attack: 0.010, decayRate: 2.6, cutoffHz: 4600, timbre: .glassBell)
                ], airBurst: AirBurstSpec(start: 0.0, duration: 0.26, amplitude: 0.09, cutoffHz: 1800), format: format, sampleRate: sampleRate)
        case .customFold:
            return render(
                duration: 0.85,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 0.48, frequency: 987.77, amplitude: 0.26, pan: 0.14,
                        attack: 0.006, decayRate: 6.2, cutoffHz: 2900, timbre: .glassBell),
                    NoteSpec(start: 0.09, duration: 0.65, frequency: 659.25, amplitude: 0.28, pan: -0.14, decayRate: 5.0, cutoffHz: 2300, timbre: .marimba)
                ], format: format, sampleRate: sampleRate)
        case .reminderTicked:
            return render(
                duration: 1.20,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 0.65, frequency: 783.99, amplitude: 0.36, pan: -0.12,
                        attack: 0.004, decayRate: 5.2, cutoffHz: 3900, timbre: .glassBell),
                    NoteSpec(
                        start: 0.085, duration: 1.05, frequency: 1174.66, amplitude: 0.34, pan: 0.15,
                        attack: 0.005, decayRate: 3.1, cutoffHz: 4600, detuneHz: 0.70, timbre: .glassBell),
                    NoteSpec(
                        start: 0.12, duration: 0.90, frequency: 1567.98, amplitude: 0.12, pan: 0.28,
                        attack: 0.010, decayRate: 3.8, cutoffHz: 5000, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .holdOrbTap:
            return render(
                duration: 0.34,
                notes: [
                    NoteSpec(start: 0.00, duration: 0.18, frequency: 420.0, amplitude: 0.30, attack: 0.003, decayRate: 24.0, cutoffHz: 1400, timbre: .marimba),
                    NoteSpec(
                        start: 0.00, duration: 0.28, frequency: 1180.0, amplitude: 0.24, pan: 0.06,
                        attack: 0.002, decayRate: 14.5, cutoffHz: 3600, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .preBreakWarning:
            return render(
                duration: 1.50,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 1.45, frequency: 261.63, amplitude: 0.26, pan: -0.15,
                        attack: 0.22, decayRate: 1.5, cutoffHz: 1200, timbre: .warmPad),
                    NoteSpec(
                        start: 0.08, duration: 1.38, frequency: 392.00, amplitude: 0.24, pan: 0.15,
                        attack: 0.25, decayRate: 1.5, cutoffHz: 1650, timbre: .warmPad),
                    NoteSpec(start: 0.18, duration: 1.25, frequency: 523.25, amplitude: 0.14, attack: 0.15, decayRate: 2.2, cutoffHz: 2200, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .breakStart:
            return render(
                duration: 2.75,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 2.65, frequency: 196.00, amplitude: 0.34, pan: -0.10,
                        attack: 0.04, decayRate: 1.15, cutoffHz: 1250, timbre: .singingBowl),
                    NoteSpec(
                        start: 0.05, duration: 2.55, frequency: 261.63, amplitude: 0.30, pan: 0.10,
                        attack: 0.03, decayRate: 1.35, cutoffHz: 1600, timbre: .singingBowl),
                    NoteSpec(
                        start: 0.14, duration: 2.30, frequency: 392.00, amplitude: 0.22, pan: -0.22,
                        attack: 0.015, decayRate: 1.85, cutoffHz: 2400, timbre: .harpPluck),
                    NoteSpec(
                        start: 0.26, duration: 2.15, frequency: 493.88, amplitude: 0.18, pan: 0.20,
                        attack: 0.015, decayRate: 2.0, cutoffHz: 2900, timbre: .glassBell),
                    NoteSpec(
                        start: 0.40, duration: 2.05, frequency: 587.33, amplitude: 0.14, pan: 0.28,
                        attack: 0.02, decayRate: 2.1, cutoffHz: 3200, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .breakEnd:
            return render(
                duration: 2.00,
                notes: [
                    NoteSpec(start: 0.00, duration: 1.40, frequency: 392.00, amplitude: 0.30, pan: -0.24, decayRate: 2.6, cutoffHz: 2600, timbre: .harpPluck),
                    NoteSpec(start: 0.11, duration: 1.50, frequency: 523.25, amplitude: 0.32, pan: -0.04, decayRate: 2.3, cutoffHz: 3100, timbre: .glassBell),
                    NoteSpec(
                        start: 0.22, duration: 1.65, frequency: 587.33, amplitude: 0.26, pan: 0.14,
                        attack: 0.010, decayRate: 2.1, cutoffHz: 3500, timbre: .glassBell),
                    NoteSpec(
                        start: 0.35, duration: 1.60, frequency: 783.99, amplitude: 0.24, pan: 0.28,
                        attack: 0.010, decayRate: 1.85, cutoffHz: 4000, detuneHz: 0.75, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .onboarding1:
            let notes = [392.00, 440.00, 523.25, 587.33, 659.25, 783.99, 1046.50]
            return synthesizeBeats(cue.rawBeatTimestamps, notes, 196.00, .marimba, format, sampleRate)
        case .onboarding2:
            let notes = [349.23, 440.00, 493.88, 523.25, 659.25, 698.46, 783.99, 987.77, 1046.50]
            return synthesizeBeats(cue.rawBeatTimestamps, notes, 174.61, .glassBell, format, sampleRate)
        case .onboarding3:
            let notes = [392.00, 493.88, 587.33, 659.25, 739.99, 783.99, 987.77, 1174.66, 987.77]
            return synthesizeBeats(cue.rawBeatTimestamps, notes, 246.94, .harpPluck, format, sampleRate)
        case .onboarding4:
            let notes = [523.25, 587.33, 659.25, 783.99, 987.77, 1046.50, 1174.66, 1318.51, 1567.98]
            return synthesizeBeats(cue.rawBeatTimestamps, notes, 261.63, .glassBell, format, sampleRate)
        case .poof:
            return render(
                duration: 0.36,
                notes: [
                    NoteSpec(start: 0.0, duration: 0.22, frequency: 260.0, amplitude: 0.14, attack: 0.004, decayRate: 18.0, cutoffHz: 1100, timbre: .marimba)
                ], airBurst: AirBurstSpec(start: 0.0, duration: 0.30, amplitude: 0.36, cutoffHz: 2400), format: format, sampleRate: sampleRate)
        }
    }

    private static func synthesizeBeats(
        _ beats: [TimeInterval],
        _ notes: [Double],
        _ padFreq: Double,
        _ timbre: Timbre,
        _ format: AVAudioFormat,
        _ sampleRate: Double
    ) -> AVAudioPCMBuffer? {
        let totalDuration = (beats.last ?? 1.5) + 0.85
        var specs: [NoteSpec] = [
            NoteSpec(
                start: 0.0, duration: totalDuration - 0.1, frequency: padFreq, amplitude: 0.18,
                attack: 0.18, decayRate: 0.9, cutoffHz: 950, timbre: .warmPad)
        ]
        for (index, time) in beats.enumerated() {
            specs.append(
                NoteSpec(
                    start: time, duration: 0.72, frequency: notes[index % notes.count],
                    amplitude: (index == 0 || index == beats.count - 1) ? 0.34 : 0.22,
                    pan: Double(index % 5 - 2) * 0.16, attack: 0.006,
                    decayRate: index == beats.count - 1 ? 2.4 : 4.8,
                    cutoffHz: 3400, detuneHz: 0.50, timbre: timbre
                ))
        }
        return render(duration: totalDuration, notes: specs, format: format, sampleRate: sampleRate)
    }

    static func synthesizeChoice(_ choice: SoundChoice, format: AVAudioFormat, sampleRate: Double) -> AVAudioPCMBuffer? {
        switch choice {
        case .none:
            return nil
        case .softChime:
            return render(
                duration: 1.85,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 1.70, frequency: 523.25, amplitude: 0.36, pan: -0.14,
                        attack: 0.010, decayRate: 2.3, cutoffHz: 2600, timbre: .glassBell),
                    NoteSpec(
                        start: 0.07, duration: 1.65, frequency: 659.25, amplitude: 0.28, pan: 0.14,
                        attack: 0.012, decayRate: 2.2, cutoffHz: 2900, timbre: .glassBell),
                    NoteSpec(
                        start: 0.14, duration: 1.50, frequency: 1046.50, amplitude: 0.14, pan: 0.22,
                        attack: 0.015, decayRate: 2.8, cutoffHz: 3600, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .crystalReturn:
            return synthesizeCue(.breakEnd, format: format, sampleRate: sampleRate)
        case .singingBowl:
            return render(
                duration: 2.80,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 2.75, frequency: 256.00, amplitude: 0.48, pan: -0.08,
                        attack: 0.055, decayRate: 1.05, cutoffHz: 1550, detuneHz: 0.90, timbre: .singingBowl),
                    NoteSpec(
                        start: 0.02, duration: 2.65, frequency: 384.00, amplitude: 0.20, pan: 0.16,
                        attack: 0.075, decayRate: 1.25, cutoffHz: 2100, detuneHz: 0.65, timbre: .singingBowl)
                ], format: format, sampleRate: sampleRate)
        case .waterDrop:
            guard let buf = makeStereoBuffer(duration: 0.78, format: format, sampleRate: sampleRate),
                let left = buf.floatChannelData?[0], let right = buf.floatChannelData?[1]
            else { return nil }
            let twoPi = 2.0 * Double.pi
            var phase = 0.0
            var filter = StereoFilterState()
            for i in 0..<Int(buf.frameLength) {
                let t = Double(i) / sampleRate
                let env = min(1.0, t / 0.006) * exp(-t * 7.8)
                phase += twoPi * (420.0 + 540.0 * (1.0 - exp(-t * 14.5))) / sampleRate
                let raw = sin(phase) * 0.56 + sin(phase * 2.0) * 0.10 * exp(-t * 18.0)
                let (l, r) = filter.lowPass(left: raw, right: raw, cutoffHz: 2400, sampleRate: sampleRate)
                left[i] = Float(l * env * 0.85)
                right[i] = Float(r * env * 0.85)
            }
            return finalizeBuffer(buf, sampleRate: sampleRate)
        case .woodTap:
            return render(
                duration: 0.50,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 0.36, frequency: 360.0, amplitude: 0.56, pan: -0.06,
                        attack: 0.003, decayRate: 15.0, cutoffHz: 1650, timbre: .marimba),
                    NoteSpec(
                        start: 0.08, duration: 0.32, frequency: 480.0, amplitude: 0.24, pan: 0.08,
                        attack: 0.003, decayRate: 18.0, cutoffHz: 1800, timbre: .marimba)
                ], format: format, sampleRate: sampleRate)
        case .windBreeze:
            return render(
                duration: 2.15,
                notes: [
                    NoteSpec(
                        start: 0.05, duration: 2.0, frequency: 329.63, amplitude: 0.22, pan: -0.22,
                        attack: 0.30, decayRate: 1.0, cutoffHz: 1500, timbre: .warmPad),
                    NoteSpec(
                        start: 0.20, duration: 1.85, frequency: 493.88, amplitude: 0.18, pan: 0.22,
                        attack: 0.35, decayRate: 1.1, cutoffHz: 1800, timbre: .warmPad)
                ], airBurst: AirBurstSpec(start: 0.0, duration: 2.0, amplitude: 0.20, cutoffHz: 1150, pan: -0.10), format: format, sampleRate: sampleRate)
        case .morningHarp:
            let arp: [ChordTone] = [
                ChordTone(start: 0.00, frequency: 392.00, amplitude: 0.32, pan: -0.32, timbre: .harpPluck),
                ChordTone(start: 0.11, frequency: 493.88, amplitude: 0.32, pan: -0.12, timbre: .harpPluck),
                ChordTone(start: 0.22, frequency: 587.33, amplitude: 0.32, pan: 0.10, timbre: .harpPluck),
                ChordTone(start: 0.34, frequency: 783.99, amplitude: 0.32, pan: 0.30, timbre: .harpPluck)
            ]
            return render(
                duration: 2.05,
                notes: arp.map {
                    NoteSpec(
                        start: $0.start, duration: 1.55, frequency: $0.frequency, amplitude: $0.amplitude, pan: $0.pan,
                        decayRate: 2.2, cutoffHz: 3200, timbre: $0.timbre)
                }, format: format, sampleRate: sampleRate)
        case .zenGong:
            return render(
                duration: 2.90,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 2.85, frequency: 174.61, amplitude: 0.48,
                        attack: 0.035, decayRate: 0.95, cutoffHz: 1100, detuneHz: 0.70, timbre: .singingBowl),
                    NoteSpec(
                        start: 0.04, duration: 2.60, frequency: 261.63, amplitude: 0.24, pan: -0.16,
                        attack: 0.05, decayRate: 1.15, cutoffHz: 1450, timbre: .singingBowl),
                    NoteSpec(
                        start: 0.08, duration: 2.40, frequency: 392.00, amplitude: 0.14, pan: 0.16,
                        attack: 0.06, decayRate: 1.4, cutoffHz: 1950, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .glassPing:
            return render(
                duration: 0.90,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 0.85, frequency: 1046.50, amplitude: 0.34, pan: 0.06,
                        attack: 0.004, decayRate: 6.0, cutoffHz: 3900, timbre: .glassBell),
                    NoteSpec(
                        start: 0.01, duration: 0.65, frequency: 1567.98, amplitude: 0.12, pan: -0.10,
                        attack: 0.006, decayRate: 8.5, cutoffHz: 4400, timbre: .glassBell)
                ], format: format, sampleRate: sampleRate)
        case .gentlePulse:
            return render(
                duration: 1.15,
                notes: [
                    NoteSpec(
                        start: 0.00, duration: 1.10, frequency: 440.00, amplitude: 0.26, pan: -0.12,
                        attack: 0.18, decayRate: 1.6, cutoffHz: 1500, timbre: .warmPad),
                    NoteSpec(
                        start: 0.06, duration: 1.04, frequency: 659.25, amplitude: 0.16, pan: 0.12,
                        attack: 0.20, decayRate: 1.8, cutoffHz: 1900, timbre: .warmPad)
                ], format: format, sampleRate: sampleRate)
        case .custom:
            return synthesizeChoice(.softChime, format: format, sampleRate: sampleRate)
        }
    }
}
