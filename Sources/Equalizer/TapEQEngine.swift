import CoreAudio
import Foundation

/// Runs the pipeline: output tap (mutes the original sound) → private aggregate [tap + device] → IOProc with the EQ.
///
/// No virtual driver needed: the macOS 14.2+ process tap captures the mix of every app,
/// and the aggregate delivers that audio as the "input" of a device whose "output" is the chosen device.
final class TapEQEngine {
    let processor = EQProcessor()
    private lazy var calls = CallDetector(flag: processor.callActive)

    private(set) var isRunning = false
    private(set) var sampleRate: Double = 48_000
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "tono.io", qos: .userInteractive)

    func start(outputUID: String) throws {
        stop()
        do {
            try createTap(outputUID: outputUID)
            try createAggregate(outputUID: outputUID)
            sampleRate = CA.scalar(aggregateID, kAudioDevicePropertyNominalSampleRate, default: Float64(48_000))
            processor.sampleRate = sampleRate
            processor.outputLatencyFrames = outputLatency(of: outputUID)
            processor.reset()

            let proc = processor
            try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, ioQueue) { _, inData, _, outData, _ in
                proc.process(input: inData, output: outData)
            }, String(localized: "Couldn’t create the audio callback"))
            calls.start()
            try check(AudioDeviceStart(aggregateID, procID), String(localized: "Couldn’t start audio"))
            isRunning = true
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        calls.stop()
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        if monitorTapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(monitorTapID) }
        monitorTapID = AudioObjectID(kAudioObjectUnknown)
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        isRunning = false
    }

    private var tapUID = ""
    private var monitorTapID = AudioObjectID(kAudioObjectUnknown)
    private var monitorTapUID: String?

    private func createTap(outputUID: String) throws {
        let exclude = CA.ownProcessObject().map { [$0] } ?? []
        // Tap on the device's own stream: comes out in its format (e.g. 44.1 kHz), with no resampling on the way.
        // The global tap runs at the system mix rate (48 kHz) and forces a conversion → "Original" sounded different.
        func make(_ desc: CATapDescription) -> OSStatus {
            desc.uuid = UUID()
            desc.name = "Tono Tap"
            desc.isPrivate = true
            desc.muteBehavior = .mutedWhenTapped // the "raw" sound is muted only while the EQ reads the tap
            tapUID = desc.uuid.uuidString
            return AudioHardwareCreateProcessTap(desc, &tapID)
        }
        var st = make(CATapDescription(excludingProcesses: exclude, deviceUID: outputUID, stream: 0))
        if st != noErr { st = make(CATapDescription(stereoGlobalTapButExcludeProcesses: exclude)) }
        if st != noErr { throw CoreAudioError(what: String(localized: "Couldn’t create the process tap"), status: st, isTapFailure: true) }

        // Second tap, NOT muted, only on this process: measures the ducking the HAL applies to our output.
        monitorTapUID = nil
        if let me = CA.ownProcessObject() {
            let mon = CATapDescription(processes: [me], deviceUID: outputUID, stream: 0)
            mon.uuid = UUID()
            mon.name = "Tono Monitor"
            mon.isPrivate = true
            mon.muteBehavior = .unmuted
            if AudioHardwareCreateProcessTap(mon, &monitorTapID) == noErr { monitorTapUID = mon.uuid.uuidString }
        }
    }

    private func createAggregate(outputUID: String) throws {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tono",
            kAudioAggregateDeviceUIDKey: "equalizer-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            // order matters: the output tap becomes input buffer 0, the monitor buffer 1
            kAudioAggregateDeviceTapListKey: ([tapUID] + (monitorTapUID.map { [$0] } ?? [])).map {
                [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true,
                 kAudioSubTapDriftCompensationQualityKey: kAudioAggregateDriftCompensationMaxQuality] // default is medium: dulls the highs
            },
        ]
        try check(AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID),
                  String(localized: "Couldn’t create the aggregate device"))
    }

    func tapSampleRate() -> Double {
        var fmt = AudioStreamBasicDescription(); var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &fmt) == noErr ? fmt.mSampleRate : 0
    }

    /// Total output latency in frames: device + safety offset + aggregate buffer + stream.
    /// Over Bluetooth this exceeds 100 ms; without compensation the spectrum runs "ahead" of the sound.
    func outputLatency(of outputUID: String) -> Int {
        let out = kAudioObjectPropertyScopeOutput
        let dev = OutputDevice.all().first { $0.uid == outputUID }?.id ?? aggregateID
        var frames = Int(CA.scalar(dev, kAudioDevicePropertyLatency, out, default: UInt32(0)))
            + Int(CA.scalar(dev, kAudioDevicePropertySafetyOffset, out, default: UInt32(0)))
            + Int(CA.scalar(aggregateID, kAudioDevicePropertyBufferFrameSize, default: UInt32(512)))
        if let stream = (CA.array(dev, kAudioDevicePropertyStreams, out) as [AudioStreamID]).first {
            frames += Int(CA.scalar(stream, kAudioStreamPropertyLatency, default: UInt32(0)))
        }
        return min(frames, EQProcessor.scopeSize - 4096)
    }

    /// Diagnostics (selftest): tap format and the effective resampling quality of each sub-tap.
    func diagnostics() -> [String] {
        var out: [String] = []
        var fmt = AudioStreamBasicDescription(); var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &fmt) == noErr {
            out.append("tap: \(Int(fmt.mSampleRate)) Hz, \(fmt.mChannelsPerFrame) channels, \(fmt.mBitsPerChannel) bits")
        }
        addr.mSelector = kAudioObjectPropertyOwnedObjects
        size = 0
        if AudioObjectGetPropertyDataSize(aggregateID, &addr, 0, nil, &size) == noErr {
            var ids = [AudioObjectID](repeating: 0, count: Int(size) / 4)
            AudioObjectGetPropertyData(aggregateID, &addr, 0, nil, &size, &ids)
            for id in ids {
                var q: UInt32 = 0, d: UInt32 = 0, qs = UInt32(4)
                var qa = AudioObjectPropertyAddress(mSelector: kAudioSubDevicePropertyDriftCompensationQuality, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                guard AudioObjectGetPropertyData(id, &qa, 0, nil, &qs, &q) == noErr else { continue }
                qa.mSelector = kAudioSubDevicePropertyDriftCompensation; qs = 4
                AudioObjectGetPropertyData(id, &qa, 0, nil, &qs, &d)
                var cls: AudioClassID = 0; qs = 4
                qa.mSelector = kAudioObjectPropertyClass
                AudioObjectGetPropertyData(id, &qa, 0, nil, &qs, &cls)
                out.append("object \(id) [\(cls == kAudioSubTapClassID ? "sub-tap" : "sub-device")]: drift=\(d) quality=0x\(String(q, radix: 16))")
            }
        }
        return out
    }

    deinit { stop() }
}
