import AVFoundation
import TabKit

/// Plays a performance through the speakers, for one window at a time.
@MainActor
protocol SoundPlaying: AnyObject {
    /// Starts at a moment of the song, in place of whatever was playing. `onInterruption` is
    /// called when it has to stop: another `owner` plays, or the headphones are pulled out.
    func play(
        _ performance: PlaybackPerformance, from seconds: Double, for owner: AnyObject,
        onInterruption: @escaping () -> Void
    ) throws(GuitarPlayer.Failure)
    /// The strings are silenced, or (at the end of the song) left to ring out.
    func stop(ringingOut: Bool)
    /// The moment of the song being heard now, in seconds.
    var position: Double { get }
}

/// The guitar all windows share: our own mixer with the recordings, a little room, the speakers.
@MainActor
final class GuitarPlayer: SoundPlaying {
    enum Failure: Error, Equatable {
        /// This recording is missing or can't be read.
        case recordings(String)
        /// There is nothing to play through.
        case device
    }

    static let shared = GuitarPlayer()

    private let folder: URL
    /// 0 in tests.
    private let volume: Float

    init(folder: URL? = nil, volume: Float = 1) {
        let set = Bundle.main.object(forInfoDictionaryKey: Self.folderKey) as? String ?? ""
        self.folder = folder ?? URL(fileURLWithPath: set)
        self.volume = volume
    }

    /// Where the recordings are, set in project.yml (until S5.6 puts them in the app).
    static let folderKey = "TabEditorSoundBanks"

    private struct Output {
        var engine: AVAudioEngine
        var mixer: GuitarMixer
    }

    private var output: Output?
    private var recordings: GuitarRecordings?
    /// Between hearing and playing (long with Bluetooth headphones).
    private var delay = 0.0
    private var onInterruption: (() -> Void)?
    private weak var owner: AnyObject?
    /// Rests the sound system when nothing has played for a while.
    private var resting: Task<Void, Never>?

    var position: Double {
        output?.mixer.position(at: Self.now - delay) ?? 0
    }

    func play(
        _ performance: PlaybackPerformance, from seconds: Double, for owner: AnyObject,
        onInterruption: @escaping () -> Void
    ) throws(Failure) {
        let previous = self.owner === owner ? nil : self.onInterruption
        self.onInterruption = nil
        previous?()
        resting?.cancel()
        if output == nil { output = try makeOutput() }
        guard let output else { throw .device }
        if !output.engine.isRunning {
            do {
                try output.engine.start()
            } catch {
                self.output = nil
                throw .device
            }
        }
        delay = output.engine.outputNode.presentationLatency
        output.mixer.play(performance, from: seconds)
        (self.owner, self.onInterruption) = (owner, onInterruption)
    }

    func stop(ringingOut: Bool) {
        onInterruption = nil
        guard let output else { return }
        if !ringingOut { output.mixer.stop() }
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.output?.engine.pause()
        }
    }

    private static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    // MARK: Setting up

    private func makeOutput() throws(Failure) -> Output {
        let recordings = try loadRecordings()
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)
        else { throw .device }
        let mixer = GuitarMixer(recordings, sampleRate: rate)
        let source = Self.source(mixer, format: format)
        let room = AVAudioUnitReverb()
        room.loadFactoryPreset(.mediumRoom)
        room.wetDryMix = 14  // as approved by ear (S5.0b)
        engine.attach(source)
        engine.attach(room)
        engine.mainMixerNode.outputVolume = volume
        do {
            try engine.connectNode(source, to: room, format: format)
            try engine.connectNode(room, to: engine.mainMixerNode, format: format)
        } catch {
            throw .device
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(deviceChanged), name: .AVAudioEngineConfigurationChange,
            object: engine)
        return Output(engine: engine, mixer: mixer)
    }

    private func loadRecordings() throws(Failure) -> GuitarRecordings {
        if let recordings { return recordings }
        let loaded: GuitarRecordings
        do throws(GuitarRecordings.Failure) {
            loaded = try GuitarRecordings(folder: folder)
        } catch {
            throw .recordings(error.file)
        }
        recordings = loaded
        return loaded
    }

    /// Called by the audio system on its own thread, so it must not belong to the main actor.
    nonisolated private static func source(
        _ mixer: GuitarMixer, format: AVAudioFormat
    ) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, time, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count == 2,
                let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            mixer.render(
                left: left, right: right, frames: Int(frames),
                clock: AVAudioTime.seconds(forHostTime: time.pointee.mHostTime))
            return noErr
        }
    }

    /// Other headphones or speakers, or none: the sound system has stopped, and is set up again
    /// for the new ones the next time something plays. Comes on any thread.
    @objc nonisolated private func deviceChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let output, !output.engine.isRunning else { return }
            let interrupted = onInterruption
            onInterruption = nil
            interrupted?()  // while the position can still be read
            NotificationCenter.default.removeObserver(
                self, name: .AVAudioEngineConfigurationChange, object: output.engine)
            self.output = nil
        }
    }
}

/// Plays nothing and stands still, for screenshots.
@MainActor
final class StillPlayer: SoundPlaying {
    var position = 0.0

    func play(
        _ performance: PlaybackPerformance, from seconds: Double, for owner: AnyObject,
        onInterruption: @escaping () -> Void
    ) throws(GuitarPlayer.Failure) {}

    func stop(ringingOut: Bool) {}
}
