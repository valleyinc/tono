import CoreAudio
import Foundation

struct CoreAudioError: LocalizedError {
    let what: String
    let status: OSStatus
    var isTapFailure = false // tap recusado: quase sempre falta de permissão de captura de áudio
    var errorDescription: String? { "\(what) (OSStatus \(status) '\(fourCC(status))')" } // técnico: aparece só no tooltip
}

private func fourCC(_ s: OSStatus) -> String {
    let n = UInt32(bitPattern: s)
    let bytes = [24, 16, 8, 0].map { UInt8((n >> $0) & 0xFF) }
    guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) else { return "\(s)" }
    return String(bytes: bytes, encoding: .ascii) ?? "\(s)"
}

@inline(__always)
func check(_ status: OSStatus, _ what: @autoclosure () -> String) throws {
    if status != noErr { throw CoreAudioError(what: what(), status: status) }
}

func address(_ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func scalar<T: BitwiseCopyable>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector,
                          _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                          default def: T) -> T {
        var addr = address(sel, scope)
        var value = def
        var size = UInt32(MemoryLayout<T>.size)
        let st = AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value)
        return st == noErr ? value : def
    }

    static func string(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var addr = address(sel)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func array<T: BitwiseCopyable>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [T] {
        var addr = address(sel, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(obj, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        return [T](unsafeUninitializedCapacity: count) { buf, initialized in
            let st = AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, buf.baseAddress!)
            initialized = st == noErr ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    /// AudioObjectID deste processo no HAL — usado para excluir o próprio app do tap (evita realimentação).
    static func ownProcessObject() -> AudioObjectID? {
        var addr = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid()
        var obj = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let st = AudioObjectGetPropertyData(system, &addr, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &obj)
        return (st == noErr && obj != kAudioObjectUnknown) ? obj : nil
    }
}

struct OutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let isBluetooth: Bool
    let sampleRate: Double
    var transport: UInt32 = 0


    static func all() -> [OutputDevice] {
        let ids: [AudioDeviceID] = CA.array(CA.system, kAudioHardwarePropertyDevices)
        return ids.compactMap { id in
            let streams: [AudioStreamID] = CA.array(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            guard !streams.isEmpty else { return nil }
            let transport: UInt32 = CA.scalar(id, kAudioDevicePropertyTransportType, default: 0)
            guard transport != kAudioDeviceTransportTypeAggregate,
                  transport != kAudioDeviceTransportTypeVirtual,
                  let uid = CA.string(id, kAudioDevicePropertyDeviceUID),
                  let name = CA.string(id, kAudioObjectPropertyName) else { return nil }
            return OutputDevice(
                id: id, uid: uid, name: name,
                isBluetooth: transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                sampleRate: CA.scalar(id, kAudioDevicePropertyNominalSampleRate, default: Float64(0)),
                transport: transport
            )
        }
    }

    static func defaultOutputID() -> AudioDeviceID {
        CA.scalar(CA.system, kAudioHardwarePropertyDefaultOutputDevice, default: AudioDeviceID(kAudioObjectUnknown))
    }
}

struct InputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32

    var isBluetooth: Bool { transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE }
    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    /// Endereço Bluetooth ("84-AC-60-E7-18-75") — a entrada e a saída do mesmo fone compartilham esse prefixo.
    var hardwareKey: String { String(uid.split(separator: ":").first ?? Substring(uid)) }

    static func all() -> [InputDevice] {
        let ids: [AudioDeviceID] = CA.array(CA.system, kAudioHardwarePropertyDevices)
        return ids.compactMap { id in
            let streams: [AudioStreamID] = CA.array(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
            guard !streams.isEmpty,
                  let uid = CA.string(id, kAudioDevicePropertyDeviceUID),
                  let name = CA.string(id, kAudioObjectPropertyName) else { return nil }
            let t: UInt32 = CA.scalar(id, kAudioDevicePropertyTransportType, default: 0)
            guard t != kAudioDeviceTransportTypeAggregate else { return nil }
            return InputDevice(id: id, uid: uid, name: name, transport: t)
        }
    }

    static var defaultID: AudioDeviceID {
        CA.scalar(CA.system, kAudioHardwarePropertyDefaultInputDevice, default: AudioDeviceID(kAudioObjectUnknown))
    }

    @discardableResult
    static func setDefault(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        var v = id
        return AudioObjectSetPropertyData(CA.system, &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v) == noErr
    }
}

extension OutputDevice {
    var hardwareKey: String { String(uid.split(separator: ":").first ?? Substring(uid)) }
}
