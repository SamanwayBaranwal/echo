import AVFoundation
import CoreAudio

/// Turns any audio into the 16 kHz mono floats TinyASR takes.
public final class Resampler {
    static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    let converter: AVAudioConverter
    public init?(from format: AVAudioFormat) {
        guard format.sampleRate > 0, let c = AVAudioConverter(from: format, to: Self.target) else { return nil }
        converter = c
    }
    public func convert(_ input: AVAudioPCMBuffer?, end: Bool = false) -> [Float] {
        let ratio = 16000 / converter.inputFormat.sampleRate
        let cap = AVAudioFrameCount(Double(input?.frameLength ?? 0) * ratio) + 4096
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.target, frameCapacity: cap) else { return [] }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            if !given, let input { given = true; status.pointee = .haveData; return input }
            status.pointee = end ? .endOfStream : .noDataNow
            return nil
        }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }
    public static func file(_ url: URL) throws -> [Float] {
        let f = try AVAudioFile(forReading: url)
        guard let r = Resampler(from: f.processingFormat),
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))
        else { throw FlowError("Unreadable audio file") }
        try f.read(into: b)
        return r.convert(b, end: true)
    }
}

public struct Microphone: Identifiable, Hashable {
    public let id: AudioDeviceID, uid: String, name: String

    public static func all() -> [Microphone] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: 0)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr, n > 0,
                  let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName),
                  !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            return Microphone(id: id, uid: uid, name: name)
        }
    }
    static func string(_ id: AudioDeviceID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
}

public final class AudioRecorder: @unchecked Sendable {
    /// 0…1 loudness, about 20 times a second, on an audio thread.
    public var onLevel: ((Float) -> Void)?
    var engine: AVAudioEngine?
    var resampler: Resampler?
    var samples: [Float] = []
    let lock = NSLock()
    var observer: NSObjectProtocol?
    /// Built ahead of time so recording starts quickly. The microphone is off until start().
    var ready: (engine: AVAudioEngine, uid: String?)?
    var started = Date(), heardFirst = true
    /// Milliseconds from start() to the first audio.
    public private(set) var startDelay = 0
    public init() {}

    static func make(_ uid: String?) -> AVAudioEngine {
        let e = AVAudioEngine()
        if let uid, let mic = Microphone.all().first(where: { $0.uid == uid }), let unit = e.inputNode.audioUnit {
            var id = mic.id
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id,
                                 UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        _ = e.inputNode.outputFormat(forBus: 0)
        e.prepare()
        return e
    }
    /// Call once the microphone is allowed, and after each recording.
    public func makeReady(microphoneUID uid: String?) {
        if engine == nil { ready = (Self.make(uid), uid) }
    }

    public func start(microphoneUID: String?) throws {
        teardown()
        lock.withLock { samples.removeAll(keepingCapacity: true) }
        started = Date()
        heardFirst = false
        do { try begin(microphoneUID) } catch {
            ready = nil               // it may have been built for a device that is gone
            try begin(microphoneUID)
        }
    }

    func begin(_ uid: String?) throws {
        let e = ready.flatMap { $0.uid == uid ? $0.engine : nil } ?? Self.make(uid)
        ready = nil
        let format = e.inputNode.inputFormat(forBus: 0)
        guard format.channelCount > 0, let r = Resampler(from: format) else { throw FlowError("No microphone found.") }
        e.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buf, _ in
            guard let self else { return }
            if !self.heardFirst { self.heardFirst = true; self.startDelay = Int(Date().timeIntervalSince(self.started) * 1000) }
            let s = r.convert(buf)
            self.lock.withLock { self.samples += s }
            let rms = sqrt(s.reduce(0) { $0 + $1 * $1 } / Float(max(s.count, 1)))
            self.onLevel?(min(1, max(0, (20 * log10(max(rms, 1e-6)) + 55) / 40)))
        }
        e.prepare()
        do { try e.start() } catch {
            e.inputNode.removeTap(onBus: 0)
            throw FlowError("The microphone could not start: \(error.localizedDescription)")
        }
        engine = e
        resampler = r
        // Headphones plugged in or out mid-dictation: carry on with the new device, keeping what was said.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            guard let self, self.engine === e else { return }
            self.teardown()
            try? self.begin(uid)
        }
    }

    func teardown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        if let tail = resampler?.convert(nil, end: true) { lock.withLock { samples += tail } }
        resampler = nil
    }

    /// `tail`: keep listening this long, for the end of a word spoken as the key is let go.
    public func stop(tail: Double = 0) -> [Float] {
        if engine != nil, tail > 0 { Thread.sleep(forTimeInterval: tail) }
        teardown()
        return lock.withLock { samples }
    }
    public var seconds: Double { lock.withLock { Double(samples.count) / 16000 } }
}
