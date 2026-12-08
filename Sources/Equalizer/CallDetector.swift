import CoreAudio
import Foundation

/// Sabe se algum OUTRO processo está capturando microfone — condição necessária para o macOS aplicar
/// o ducking de chamadas. Escreve o resultado num ponteiro que a thread de áudio lê sem lock.
///
/// O HAL notifica mudanças na lista de processos, mas (macOS 26) NÃO notifica IsRunningInput por
/// processo; por isso há também uma leitura a cada 50 ms — é o que limita o atraso ao fim da chamada.
final class CallDetector {
    let active: UnsafeMutablePointer<Bool>
    private let queue = DispatchQueue(label: "equalizer.calls")
    private var watched: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var listBlock: AudioObjectPropertyListenerBlock?
    private let me = CA.ownProcessObject()
    /// Só para testes automatizados: PIDs a ignorar (ex.: o processo monitor). EQ_IGNORE_PIDS=123,456
    private let ignoredPIDs = Set((ProcessInfo.processInfo.environment["EQ_IGNORE_PIDS"] ?? "")
        .split(separator: ",").compactMap { pid_t($0) })
    private var timer: DispatchSourceTimer?

    init(flag: UnsafeMutablePointer<Bool>) { active = flag }

    func start() {
        queue.sync {
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.rescan() }
            var addr = address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectAddPropertyListenerBlock(CA.system, &addr, queue, b)
            listBlock = b
            rescan()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50), leeway: .milliseconds(5))
            t.setEventHandler { [weak self] in self?.evaluate() }
            t.resume()
            timer = t
        }
    }

    func stop() {
        queue.sync {
            var addr = address(kAudioHardwarePropertyProcessObjectList)
            if let listBlock { AudioObjectRemovePropertyListenerBlock(CA.system, &addr, queue, listBlock) }
            listBlock = nil
            timer?.cancel(); timer = nil
            var inAddr = address(kAudioProcessPropertyIsRunningInput)
            for (obj, blk) in watched { AudioObjectRemovePropertyListenerBlock(obj, &inAddr, queue, blk) }
            watched.removeAll()
            active.pointee = false
        }
    }

    /// Roda na `queue`.
    private func rescan() {
        let procs: [AudioObjectID] = CA.array(CA.system, kAudioHardwarePropertyProcessObjectList)
        let current = Set(procs.filter { $0 != me && !ignoredPIDs.contains(CA.scalar($0, kAudioProcessPropertyPID, default: pid_t(0))) })
        var inAddr = address(kAudioProcessPropertyIsRunningInput)
        for (obj, blk) in watched where !current.contains(obj) {
            AudioObjectRemovePropertyListenerBlock(obj, &inAddr, queue, blk)
            watched[obj] = nil
        }
        for obj in current where watched[obj] == nil {
            let blk: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.evaluate() }
            if AudioObjectAddPropertyListenerBlock(obj, &inAddr, queue, blk) == noErr { watched[obj] = blk }
        }
        evaluate()
    }

    private func evaluate() {
        // chamada = captura E reprodução no mesmo processo (WhatsApp, FaceTime, Meet…). Só captura
        // (Siri, gravadores, leitores de tap) não dispara o ducking do processamento de voz.
        active.pointee = watched.keys.contains {
            CA.scalar($0, kAudioProcessPropertyIsRunningInput, default: UInt32(0)) != 0
                && CA.scalar($0, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0
        }
    }
}
