import AVFoundation
import AudioToolbox
import CoreAudio

enum AudioRecorderError: LocalizedError {
    case engineStart(String)
    case noAudioInput
    var errorDescription: String? {
        switch self {
        case .engineStart(let m): return L("Audio-Engine konnte nicht starten.", "Audio engine could not start.") + " \(m)"
        case .noAudioInput: return L("Kein Mikrofon verfügbar. Bitte Audio-Eingang prüfen und erneut versuchen.", "No microphone available. Please check your audio input and try again.")
        }
    }
}

/// Everything the render callback touches, created before the unit starts and
/// released only after it stops. The audio thread must never race the main
/// thread over these references, so ownership is handed over wholesale.
final class CaptureSink {
    let sampleRate: Double
    let channelCount: Int
    /// 1-based device channel to record, or 0 for the first two mixed to mono.
    let channel: Int
    let monoFormat: AVAudioFormat
    let targetFormat: AVAudioFormat
    let converter: AVAudioConverter
    let file: AVAudioFile
    private let bytesPerFrame: Int
    private let capacityFrames: Int
    private let storage: UnsafeMutableRawPointer
    private let list: UnsafeMutableAudioBufferListPointer
    /// Written on the audio thread, read on the main thread only after the unit
    /// has stopped — by then the callback has returned for good.
    private(set) var callbacks = 0
    private(set) var dropped = 0

    /// The device side is raw interleaved float32 with any channel count:
    /// `AVAudioFormat` refuses more than two channels without a layout, so the
    /// chosen channel is picked out by hand and only a mono format reaches it.
    init?(sampleRate: Double, channelCount: Int, channel: Int, targetFormat: AVAudioFormat,
          file: AVAudioFile, maxFrames: Int) {
        guard channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let converter = AVAudioConverter(from: mono, to: targetFormat) else { return nil }
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.channel = AudioRecorder.effectiveChannel(requested: channel, hardware: channelCount)
        self.monoFormat = mono
        self.targetFormat = targetFormat
        self.converter = converter
        self.file = file
        self.capacityFrames = maxFrames
        self.bytesPerFrame = channelCount * MemoryLayout<Float>.size
        self.storage = UnsafeMutableRawPointer.allocate(byteCount: maxFrames * bytesPerFrame,
                                                       alignment: MemoryLayout<Float>.alignment)
        self.list = AudioBufferList.allocate(maximumBuffers: 1)
        list[0] = AudioBuffer(mNumberChannels: UInt32(channelCount),
                              mDataByteSize: UInt32(maxFrames * bytesPerFrame),
                              mData: storage)
    }

    deinit {
        storage.deallocate()
        free(list.unsafeMutablePointer)
    }

    /// Whether a callback of this size has room to land in. A callback larger
    /// than the buffer cannot be rendered at all, so it becomes a hole in the
    /// recording — one that has to be counted rather than ignored.
    func accepts(frames: UInt32) -> Bool { Int(frames) <= capacityFrames }

    func noteDropped() { dropped += 1 }

    func render(unit: AudioUnit,
                flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                timestamp: UnsafePointer<AudioTimeStamp>,
                frames: UInt32) {
        callbacks += 1
        guard accepts(frames: frames) else { noteDropped(); return }
        list[0].mDataByteSize = UInt32(Int(frames) * bytesPerFrame)
        guard AudioUnitRender(unit, flags, timestamp, 1, frames, list.unsafeMutablePointer) == noErr,
              let input = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: frames),
              let mono = input.floatChannelData?[0]
        else { noteDropped(); return }
        input.frameLength = frames
        let samples = storage.assumingMemoryBound(to: Float.self)
        let stride = channelCount
        let count = Int(frames)
        if channel > 0 {
            let offset = channel - 1
            for i in 0..<count { mono[i] = samples[i * stride + offset] }
        } else if stride > 1 {
            for i in 0..<count { mono[i] = (samples[i * stride] + samples[i * stride + 1]) * 0.5 }
        } else {
            for i in 0..<count { mono[i] = samples[i] }
        }

        let ratio = targetFormat.sampleRate / sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio + 16)
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            noteDropped(); return
        }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return input
        }
        // A zero-length result is the converter buffering for the next call, not
        // a loss — only a real error costs samples.
        if error != nil { noteDropped() } else if out.frameLength > 0 { try? file.write(from: out) }
    }
}

/// Records microphone audio as a 16 kHz mono 16-bit WAV (replaces stt-record.sh).
/// Writes to `outputURL` so the HUD AudioLevelReader can tail the same file.
///
/// Capture runs on a bare input-only AUHAL rather than `AVAudioEngine`. An
/// engine always owns an output node bound to the *default output device*, and
/// starting it tears that device's stream down and rebuilds it — measured at a
/// ~200 ms interruption. On a Bluetooth headset that renegotiation is plainly
/// audible as a mode switch with a volume jump, every single time a dictation
/// starts, no matter which microphone was selected. A bare input unit has no
/// output side and leaves playback devices strictly alone. This is also what
/// `sox` did in the shell backend, back when the problem did not exist.
protocol AudioRecording: AnyObject {
    var isRecording: Bool { get }
    func start(outputURL: URL, input: AudioInputResolution, channel: Int) throws
    func stop() -> URL?
    func cancel()
}

final class AudioRecorder: AudioRecording {
    static let targetSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    private var unit: AudioUnit?
    private var sink: CaptureSink?
    private(set) var isRecording = false
    private var outputURL: URL?

    /// A device that reports 0 Hz or 0 channels cannot be recorded from — it is
    /// what an input reports after the device it referred to went away
    /// (sleep/wake, dock or display connects).
    static func isUsableInputFormat(sampleRate: Double, channelCount: AVAudioChannelCount) -> Bool {
        sampleRate > 0 && channelCount > 0
    }

    /// The channel actually recorded: the requested 1-based one when the device
    /// has it, else 0 (first two channels mixed to mono).
    static func effectiveChannel(requested: Int, hardware: Int) -> Int {
        (1...max(hardware, 1)).contains(requested) ? requested : 0
    }

    // MARK: Unit setup

    private static func makeInputUnit() -> AudioUnit? {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0,
                                                    componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { return nil }
        var unit: AudioUnit?
        guard AudioComponentInstanceNew(component, &unit) == noErr, let unit else { return nil }
        // Element 1 is the input bus, element 0 the output bus. Enabling only
        // the former is what keeps this unit off every playback device.
        var on: UInt32 = 1
        var off: UInt32 = 0
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                             &on, UInt32(MemoryLayout<UInt32>.size))
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                             &off, UInt32(MemoryLayout<UInt32>.size))
        return unit
    }

    private static func bind(_ unit: AudioUnit, to device: AudioDeviceID) -> Bool {
        var id = device
        return AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                    &id, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr
    }

    /// The hardware format of the bound device's input bus.
    private static func hardwareFormat(_ unit: AudioUnit) -> AudioStreamBasicDescription? {
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1,
                                   &asbd, &size) == noErr else { return nil }
        return asbd
    }

    private static func maximumFrames(_ unit: AudioUnit) -> Int {
        var frames = UInt32(4096)
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioUnitGetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
                             &frames, &size)
        return Int(frames)
    }

    /// The unit reports the slice size it intends to use, but the HAL is free to
    /// hand the callback a larger block — when another client raises the device
    /// buffer size, for instance. Sizing to a floor well above the usual 512
    /// frames costs a few kilobytes and keeps those callbacks from becoming
    /// holes in the recording.
    static func captureCapacity(reported: Int) -> Int { max(reported, 4096) }

    // MARK: Recording

    func start(outputURL: URL, input: AudioInputResolution = .systemDefault, channel: Int = 0) throws {
        self.outputURL = outputURL
        try? FileManager.default.removeItem(at: outputURL)

        guard let unit = Self.makeInputUnit() else {
            throw AudioRecorderError.engineStart("no HAL input unit")
        }
        if case .device(let deviceID) = input, !Self.bind(unit, to: deviceID) {
            AppLogger.log("audio_input_bind_failed device=\(deviceID)")
        }

        guard let hardware = Self.hardwareFormat(unit),
              Self.isUsableInputFormat(sampleRate: hardware.mSampleRate,
                                       channelCount: hardware.mChannelsPerFrame)
        else {
            AudioComponentInstanceDispose(unit)
            throw AudioRecorderError.noAudioInput
        }

        // Take every device channel as interleaved float at the device's own
        // rate; the sink picks the wanted channel and the converter resamples.
        guard let targetFormat = AVAudioFormat(settings: Self.targetSettings) else {
            AudioComponentInstanceDispose(unit)
            throw AudioRecorderError.engineStart("invalid capture format")
        }
        let channels = hardware.mChannelsPerFrame
        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: hardware.mSampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: channels * 4, mFramesPerPacket: 1, mBytesPerFrame: channels * 4,
            mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        guard AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
                                   &clientFormat,
                                   UInt32(MemoryLayout<AudioStreamBasicDescription>.size)) == noErr else {
            AudioComponentInstanceDispose(unit)
            throw AudioRecorderError.engineStart("device rejected the capture format")
        }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forWriting: outputURL, settings: Self.targetSettings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
        guard let sink = CaptureSink(sampleRate: hardware.mSampleRate, channelCount: Int(channels),
                                     channel: channel, targetFormat: targetFormat,
                                     file: file,
                                     maxFrames: Self.captureCapacity(reported: Self.maximumFrames(unit))) else {
            AudioComponentInstanceDispose(unit)
            throw AudioRecorderError.engineStart("no converter for input format")
        }

        var callback = AURenderCallbackStruct(
            inputProc: { refCon, flags, timestamp, _, frames, _ -> OSStatus in
                let recorder = Unmanaged<AudioRecorder>.fromOpaque(refCon).takeUnretainedValue()
                if let unit = recorder.unit, let sink = recorder.sink {
                    sink.render(unit: unit, flags: flags, timestamp: timestamp, frames: frames)
                }
                return noErr
            },
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                             &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size))

        // Publish before starting: the callback fires as soon as the unit runs.
        self.unit = unit
        self.sink = sink

        let initStatus = AudioUnitInitialize(unit)
        guard initStatus == noErr else {
            teardown()
            throw AudioRecorderError.engineStart("initialize failed (\(initStatus))")
        }
        let startStatus = AudioOutputUnitStart(unit)
        guard startStatus == noErr else {
            AudioUnitUninitialize(unit)
            teardown()
            throw AudioRecorderError.engineStart("start failed (\(startStatus))")
        }
        isRecording = true
    }

    @discardableResult
    func stop() -> URL? {
        guard isRecording, let unit else { return nil }
        // Stopping first guarantees the callback has returned before the sink —
        // and with it the WAV file — is released.
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        isRecording = false
        // Safe to read now: the unit is stopped, so the audio thread is done
        // with the sink. A non-zero drop count means the WAV has holes in it.
        if let sink {
            AppLogger.log("capture_stats callbacks=\(sink.callbacks) dropped=\(sink.dropped)")
        }
        teardown()          // releasing the AVAudioFile flushes + finalizes the header
        let finishedURL = outputURL
        outputURL = nil
        return finishedURL
    }

    func cancel() {
        let cancelledURL = outputURL
        _ = stop()
        outputURL = nil
        if let url = cancelledURL { try? FileManager.default.removeItem(at: url) }
    }

    private func teardown() {
        if let unit { AudioComponentInstanceDispose(unit) }
        unit = nil
        sink = nil
    }
}
