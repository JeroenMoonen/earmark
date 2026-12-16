// EarmarkCore: Core Audio process taps that send one app's audio to a chosen output device.

import AudioToolbox
import CoreAudio


// MARK: Core Audio helpers

public let system = AudioObjectID(kAudioObjectSystemObject)

public func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
public func ids(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var a = addr(sel, scope), size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(obj, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var out = [AudioObjectID](repeating: 0, count: Int(size) / 4)
    return AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &out) == noErr ? out : []
}
public func string(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
    var a = addr(sel), size = UInt32(MemoryLayout<CFString?>.size), s: Unmanaged<CFString>?
    guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &s) == noErr else { return nil }
    return s?.takeRetainedValue() as String?
}
public func uint(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> UInt32 {
    var a = addr(sel), size = UInt32(4), v: UInt32 = 0
    AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v)
    return v
}
public func path(_ p: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(p, &buf, 4096) > 0 ? String(cString: buf) : ""
}
/// Helpers live inside the main app (Brave Browser.app/.../Brave Browser Helper.app), so group by the outermost .app.
public func appPath(_ exe: String) -> String {
    guard let r = exe.range(of: ".app/") else { return exe }
    return String(exe[..<r.lowerBound]) + ".app"
}

public func defaultOutputUID() -> String? {
    string(AudioObjectID(uint(system, kAudioHardwarePropertyDefaultOutputDevice)), kAudioDevicePropertyDeviceUID)
}

public struct Device: Hashable {
    public let uid: String, name: String
    /// The device's own macOS volume 0...1 (macOS keeps one per output); nil if it has no volume control.
    public let volume: Float?
    public init(uid: String, name: String, volume: Float? = nil) { self.uid = uid; self.name = name; self.volume = volume }
}

public func outputVolume(_ d: AudioObjectID) -> Float? {
    var a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput), size = UInt32(4), v: Float32 = 0
    return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr ? v : nil
}

public func outputDevices() -> [Device] {
    ids(system, kAudioHardwarePropertyDevices).compactMap { d in
        guard !ids(d, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
              let name = string(d, kAudioObjectPropertyName), !name.hasPrefix("Earmark"),
              let uid = string(d, kAudioDevicePropertyDeviceUID) else { return nil }
        return Device(uid: uid, name: name, volume: outputVolume(d))
    }
}

// MARK: Router: one app's processes -> one device

public final class Router {
    public let deviceUID: String
    public let live: Bool  // false: device is gone, so the app is only muted until it comes back
    private let tapUUID = UUID()
    private var tap = AudioObjectID(kAudioObjectUnknown), agg = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    nonisolated(unsafe) var calls = 0
    /// 0...1, read on the audio thread; a torn read of a Float is harmless here.
    nonisolated(unsafe) public var volume: Float = 1
    let started = Date()

    public init?(processes: [AudioObjectID], deviceUID: String, live: Bool) {
        self.deviceUID = deviceUID; self.live = live
        guard AudioHardwareCreateProcessTap(description(processes), &tap) == noErr else { return nil }
        guard live else { return }
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Earmark",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUUID.uuidString, kAudioSubTapDriftCompensationKey: true]],
            // No kAudioAggregateDeviceTapAutoStartKey: with it, IO does not run until the tapped app starts playing.
        ]
        guard AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&procID, agg, nil, { [unowned self] _, inData, _, outData, _ in
                  self.calls += 1
                  // ponytail: the tap is the last input stream; a device's own mic streams (if any) come first and are ignored.
                  let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData)).last { $0.mData != nil }
                  copy(src, into: UnsafeMutableAudioBufferListPointer(outData), gain: self.volume)
              }) == noErr,
              AudioDeviceStart(agg, procID) == noErr else { stop(); return nil }
    }

    private func description(_ processes: [AudioObjectID]) -> CATapDescription {
        let d = CATapDescription(stereoMixdownOfProcesses: processes)
        d.uuid = tapUUID
        d.muteBehavior = live ? .mutedWhenTapped : .muted
        d.isPrivate = true
        return d
    }

    /// Returns false if Core Audio refused, so the caller can rebuild instead of leaving new processes unrouted.
    public func update(_ processes: [AudioObjectID]) -> Bool {
        var a = addr(kAudioTapPropertyDescription), ref: CFTypeRef = description(processes)
        return AudioObjectSetPropertyData(tap, &a, 0, nil, UInt32(MemoryLayout<CFTypeRef>.size), &ref) == noErr
    }

    public func stop() {
        if let procID { AudioDeviceStop(agg, procID); AudioDeviceDestroyIOProcID(agg, procID) }
        if agg != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agg) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procID = nil; agg = kAudioObjectUnknown; tap = kAudioObjectUnknown
    }

    /// Stuck at zero calls a few seconds after start means macOS denied the audio capture permission.
    public var blocked: Bool { live && calls == 0 && Date().timeIntervalSince(started) > 5 }
}

/// Stereo tap -> any output layout: L/R to the first two channels, averaged for a mono output (AirPods in a call), times gain.
public func copy(_ src: AudioBuffer?, into outs: UnsafeMutableAudioBufferListPointer, gain: Float = 1) {
    let totalCh = outs.reduce(0) { $0 + Int($1.mNumberChannels) }
    var ch0 = 0
    for out in outs {
        guard let d = out.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let n = Int(out.mNumberChannels), frames = Int(out.mDataByteSize) / 4 / max(n, 1)
        memset(d, 0, Int(out.mDataByteSize))
        if let src, let s = src.mData?.assumingMemoryBound(to: Float.self) {
            let sc = Int(src.mNumberChannels)
            for f in 0..<min(frames, Int(src.mDataByteSize) / 4 / max(sc, 1)) {
                for c in 0..<n {
                    let g = ch0 + c
                    d[f * n + c] = gain * (totalCh == 1 ? (s[f * sc] + s[f * sc + sc - 1]) / 2 : (g < sc ? s[f * sc + g] : 0))
                }
            }
        }
        ch0 += n
    }
}

