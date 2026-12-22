import AVFoundation
import Synchronization

// macOS's own voice detection on a microphone, plus a loudness check so that a faint voice, such as a television in
// another room, is ignored. While Llynx speaks, the loudness comes from Voice, which removes Llynx's own voice from
// the microphone (`echoFree`). The audio is reduced to its loudness and never kept.
// The microphone is open only while this object exists.
final class Microphone {
    let kind: String  // How the microphone is connected, such as "bltn" (built in) or "blue" (Bluetooth), for the report.
    // A voice must reach this loudness, in decibels below full scale. Changed with `defaults write io.llynx.skydive-preview voiceLevel -50`.
    let threshold = UserDefaults.standard.object(forKey: "voiceLevel") as? Double ?? -45
    let echoFree = Meter()
    private(set) var loudestIgnored: Double?, loudestHeard: Double?, removedEcho = false
    private let device: AudioObjectID, raw = Meter()
    private var clean: (level: Double, at: Date)?
    private var reading: AudioDeviceIOProcID?

    // Uses the current microphone, or the Mac's own when the current one has no voice detection.
    init() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw Problem(errorDescription: "the microphone is not allowed") }
        let current = Self.value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) ?? 0
        let builtIn = Self.devices().first { Self.transport($0) == kAudioDeviceTransportTypeBuiltIn && Self.detects($0) }
        guard let device = Self.detects(current) ? current : builtIn else {
            throw Problem(errorDescription: "the \(Self.code(Self.transport(current))) microphone has no voice detection")
        }
        (self.device, kind) = (device, Self.code(Self.transport(device)))
        guard Self.deliversFloats(device) else { throw Problem(errorDescription: "the \(kind) microphone’s sound format is not supported") }
        var address = Self.address(kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioObjectPropertyScopeInput), on: UInt32 = 1
        let raw = raw
        let status = [AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &on),
                      AudioDeviceCreateIOProcIDWithBlock(&reading, device, nil) { _, input, _, _, _ in
                          let buffer = input.pointee.mBuffers
                          raw.add(UnsafeBufferPointer(start: buffer.mData?.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / 4))
                      }]
        guard status.allSatisfy({ $0 == noErr }), AudioDeviceStart(device, reading) == noErr else {
            throw Problem(errorDescription: "the \(kind) microphone did not start")
        }
    }

    deinit {
        if let reading {
            AudioDeviceStop(device, reading)
            AudioDeviceDestroyIOProcID(device, reading)
        }
        var address = Self.address(kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioObjectPropertyScopeInput), off: UInt32 = 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
    }

    // Whether macOS hears a voice that is loud enough since the last call. Call it often: about every 50 ms.
    func hearsVoice() -> Bool {
        let all = raw.take()
        if let level = echoFree.take() { (clean, removedEcho) = ((level, Date()), true) }
        // The cleaned sound comes in pieces about a tenth of a second apart; in between, the last piece stands.
        // Without it, as before Llynx speaks and after it stops, use everything the microphone hears.
        let recent = clean.flatMap { Date().timeIntervalSince($0.at) < 0.5 ? $0.level : nil }
        guard Self.value(device, kAudioDevicePropertyVoiceActivityDetectionState, kAudioObjectPropertyScopeInput) == 1,
              let level = recent ?? all else { return false }
        if level < threshold {
            loudestIgnored = max(loudestIgnored ?? level, level)
            return false
        }
        loudestHeard = max(loudestHeard ?? level, level)
        return true
    }

    // For the report: how loud the voices were that macOS heard while Llynx listened.
    var loudness: String {
        func decibels(_ level: Double?) -> String { level.map { String(format: "%.0f dB", $0) } ?? "none" }
        let failure = echoFree.failure.map { " (error \($0))" } ?? ""
        return "\(removedEcho ? "echo removed" : "echo NOT removed\(failure)"); voices too faint: up to \(decibels(loudestIgnored)); "
            + "loud enough: up to \(decibels(loudestHeard)); needed \(decibels(threshold))"
    }

    // Where Llynx's voice comes out, such as "ispk" (the Mac's speakers), "hdpn" (headphones) or "blue" (Bluetooth), for the report.
    static var output: String {
        let device = value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        return code(value(device, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput) ?? transport(device))
    }

    // The loudest moment since it was last taken, in decibels, or nil if no sound came in. Written on the audio thread,
    // so it takes no locks. A positive Float's bits sort like the Float, so the larger bits are the louder; 0 means none.
    final class Meter: Sendable {
        private let bits = Atomic<UInt32>(0), error = Atomic<Int>(0)

        // Why Voice couldn't remove the echo.
        func failed(_ code: Int) { error.store(code, ordering: .relaxed) }
        var failure: Int? { let code = error.load(ordering: .relaxed); return code == 0 ? nil : code }

        func add(_ samples: UnsafeBufferPointer<Float>) {
            guard !samples.isEmpty else { return }
            let mean = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
            bits.max(max(mean.squareRoot(), 1e-9).bitPattern, ordering: .relaxed)
        }
        func take() -> Double? {
            let bits = bits.exchange(0, ordering: .relaxed)
            return bits == 0 ? nil : 20 * log10(Double(Float(bitPattern: bits)))
        }
    }

    private static func deliversFloats(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), stream = AudioStreamID(), size = UInt32(MemoryLayout<AudioStreamID>.size)
        var format = AudioStreamBasicDescription(), formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), virtual = Self.address(kAudioStreamPropertyVirtualFormat)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &stream) == noErr
            && AudioObjectGetPropertyData(stream, &virtual, 0, nil, &formatSize, &format) == noErr
            && format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
    }
    private static func detects(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioObjectPropertyScopeInput)
        return device != 0 && AudioObjectHasProperty(device, &address)
    }
    private static func transport(_ device: AudioObjectID) -> UInt32 { value(device, kAudioDevicePropertyTransportType) ?? 0 }
    private static func code(_ value: UInt32) -> String { String(decoding: withUnsafeBytes(of: value.bigEndian, Array.init), as: UTF8.self) }
    private static func devices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices)
        return devices
    }
    // Every other property read here is one UInt32: a device, a transport or a state.
    private static func value(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
