import CoreAudio
import Foundation

/// Knows whether some OTHER process is capturing the microphone — required for macOS to apply call
/// ducking. Writes the result to a pointer the audio thread reads without a lock.
///
/// The HAL notifies process-list changes but (macOS 26) does NOT notify per-process IsRunningInput;
/// so there's also a 50 ms poll — that's what bounds the delay when a call ends.
final class CallDetector {
    let active: UnsafeMutablePointer<Bool>
    private let queue = DispatchQueue(label: "equalizer.calls")
    private var watched: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var listBlock: AudioObjectPropertyListenerBlock?
    private let me = CA.ownProcessObject()
    /// Automated tests only: PIDs to ignore (e.g. the monitor process). EQ_IGNORE_PIDS=123,456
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

    /// Runs on `queue`.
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
        // call = capture AND playback in the same process (WhatsApp, FaceTime, Meet…). Capture alone
        // (Siri, recorders, tap readers) doesn't trigger voice-processing ducking.
        active.pointee = watched.keys.contains {
            CA.scalar($0, kAudioProcessPropertyIsRunningInput, default: UInt32(0)) != 0
                && CA.scalar($0, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0
        }
    }
}
