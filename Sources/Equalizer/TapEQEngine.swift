import CoreAudio
import Foundation

/// Liga o pipeline: tap global (silencia a saída original) → aggregate privado [tap + fone] → IOProc com o EQ.
///
/// Nenhum driver virtual é necessário: o Process Tap do macOS 14.2+ captura o mix de todos os apps,
/// e o aggregate entrega esse áudio como "entrada" de um device cuja "saída" é o aparelho escolhido.
final class TapEQEngine {
    let processor = EQProcessor()
    private lazy var calls = CallDetector(flag: processor.callActive)

    private(set) var isRunning = false
    private(set) var sampleRate: Double = 48_000
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "equalizer.io", qos: .userInteractive)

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
        // Tap do stream do próprio fone: sai no formato dele (ex.: 44,1 kHz), sem reamostragem no caminho.
        // O tap global sai na taxa do mix do sistema (48 kHz) e obriga a converter → "Original" soava diferente.
        func make(_ desc: CATapDescription) -> OSStatus {
            desc.uuid = UUID()
            desc.name = "Equalizer Tap"
            desc.isPrivate = true
            desc.muteBehavior = .mutedWhenTapped // o som "cru" some só enquanto o EQ está lendo o tap
            tapUID = desc.uuid.uuidString
            return AudioHardwareCreateProcessTap(desc, &tapID)
        }
        var st = make(CATapDescription(excludingProcesses: exclude, deviceUID: outputUID, stream: 0))
        if st != noErr { st = make(CATapDescription(stereoGlobalTapButExcludeProcesses: exclude)) }
        if st != noErr { throw CoreAudioError(what: String(localized: "Couldn’t create the process tap"), status: st, isTapFailure: true) }

        // Segundo tap, NÃO silenciado, só deste processo: mede o ducking que o HAL aplica à nossa saída.
        monitorTapUID = nil
        if let me = CA.ownProcessObject() {
            let mon = CATapDescription(processes: [me], deviceUID: outputUID, stream: 0)
            mon.uuid = UUID()
            mon.name = "Equalizer Monitor"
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
            // a ordem importa: o tap global vira o buffer de entrada 0, o monitor o buffer 1
            kAudioAggregateDeviceTapListKey: ([tapUID] + (monitorTapUID.map { [$0] } ?? [])).map {
                [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true,
                 kAudioSubTapDriftCompensationQualityKey: kAudioAggregateDriftCompensationMaxQuality] // padrão é médio: tira brilho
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

    /// Latência total de saída em quadros: device + safety offset + buffer do aggregate + stream.
    /// No Bluetooth isso passa de 100 ms; sem compensar, o espectro "adianta" em relação ao som.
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

    /// Diagnóstico (selftest): formato do tap global e qualidade de reamostragem efetiva de cada sub-tap.
    func diagnostics() -> [String] {
        var out: [String] = []
        var fmt = AudioStreamBasicDescription(); var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &fmt) == noErr {
            out.append("tap: \(Int(fmt.mSampleRate)) Hz, \(fmt.mChannelsPerFrame) canais, \(fmt.mBitsPerChannel) bits")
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
                out.append("objeto \(id) [\(cls == kAudioSubTapClassID ? "sub-tap" : "sub-device")]: drift=\(d) qualidade=0x\(String(q, radix: 16))")
            }
        }
        return out
    }

    deinit { stop() }
}
