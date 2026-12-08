import CoreAudio
import Foundation
import Observation

/// Simple controls for people who don't want to touch 10 bands. Each one moves several weighted bands,
/// so they coexist with fine-tuning: the value shown is the weighted average of the bands it covers.
enum ToneControl: String, CaseIterable, Identifiable {
    case bass, voice, brilliance
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bass: String(localized: "Bass")
        case .voice: String(localized: "Voice")
        case .brilliance: String(localized: "Treble")
        }
    }
    var symbol: String { switch self { case .bass: "speaker.wave.3.fill"; case .voice: "person.wave.2.fill"; case .brilliance: "sparkles" } }
    //                                          31   62  125  250  500   1k   2k   4k   8k  16k
    var weights: [Double] {
        switch self {
        case .bass:       [1.0, 1.0, 0.7, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        case .voice:      [0.0, 0.0, 0.0, 0.2, 0.5, 0.9, 1.0, 0.6, 0.0, 0.0]
        case .brilliance: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.2, 0.6, 1.0, 1.0]
        }
    }
}

/// Built-in preset: `name` is a stable identifier ("bassBoost"), shown translated.
/// User preset: `name` is the text the user typed, shown as is.
struct Preset: Identifiable, Hashable, Codable {
    var id: String { name }
    let name: String
    let gains: [Double]
    var isCustom = false

    var displayName: String {
        isCustom ? name : Bundle.main.localizedString(forKey: "preset.\(name)", value: name, table: nil)
    }
}

@MainActor @Observable
final class EQModel {
    nonisolated static let frequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    nonisolated static let q = 1.41 // ~1 octave per band
    nonisolated static let range = -12.0...12.0

    nonisolated static let builtInPresets: [Preset] = [
        Preset(name: "flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(name: "bassBoost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        Preset(name: "bassMax", gains: [9, 8, 6, 3, 0, -1, -1, 0, 0, 0]),
        Preset(name: "trebleBoost", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        Preset(name: "loudness", gains: [5, 4, 1, 0, -1, 0, -1, 1, 4, 3]),
        Preset(name: "vocal", gains: [-2, -2, -1, 1, 3, 4, 3, 2, 0, -1]),
        Preset(name: "podcast", gains: [-5, -4, -1, 1, 3, 4, 4, 2, 0, -2]),
        Preset(name: "rock", gains: [5, 4, 2, -1, -2, -1, 2, 3, 4, 4]),
        Preset(name: "pop", gains: [-1, 1, 3, 4, 3, 0, -1, -1, 0, 1]),
        Preset(name: "electronic", gains: [6, 5, 2, 0, -2, 0, 1, 2, 4, 5]),
        Preset(name: "hipHop", gains: [6, 5, 2, 3, -1, -1, 1, 0, 2, 3]),
        Preset(name: "jazz", gains: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
        Preset(name: "classical", gains: [4, 3, 2, 1, -1, -1, 0, 2, 3, 4]),
    ]

    /// Version 1 names (QCY Equalizer, in Portuguese) → current identifiers.
    private static let legacyPresetIDs = [
        "Flat": "flat", "Graves+": "bassBoost", "Super Graves": "bassMax", "Agudos+": "trebleBoost",
        "Loudness": "loudness", "Vocal": "vocal", "Podcast": "podcast", "Rock": "rock", "Pop": "pop",
        "Eletrônica": "electronic", "Hip-Hop": "hipHop", "Jazz": "jazz", "Clássica": "classical",
    ]

    // MARK: published state
    var gains: [Double] = Array(repeating: 0, count: frequencies.count) { didSet { parametersChanged() } }
    var preamp: Double = 0 { didSet { parametersChanged() } }   // dB, manual
    var autoHeadroom = true { didSet { parametersChanged() } }  // subtracts the largest boost so it doesn't clip
    var bypass = false { didSet { parametersChanged() } }       // quick A/B without stopping the tap
    var presetName: String? = "flat"
    var customPresets: [Preset] = []
    var devices: [OutputDevice] = []
    var selectedUID: String? { didSet { if oldValue != selectedUID { save(); if wantsOn { restart() } } } } // nil = follow the system output
    private(set) var systemOutputID = OutputDevice.defaultOutputID()
    private var runningUID: String?
    private(set) var isRunning = false
    var wantsOn = false { didSet { save() } }                   // the user wants the EQ on (restarts on reconnect)
    var keepVolumeDuringCalls = true { didSet { parametersChanged() } } // cancels call ducking (WhatsApp, FaceTime…)
    var avoidHeadsetMic = false { didSet { save(); enforceMicPolicy() } } // never lets the headset mic be the default input
    var callMicUID: String? { didSet { save(); applyCallMic() } }      // nil = automatic (built-in, else the first non-Bluetooth)
    private(set) var callMics: [InputDevice] = []                     // microphones that don't drop the headphones to HFP
    var errorMessage: String?
    private(set) var needsPermission = false                           // the tap was refused (permission)
    private(set) var sampleRate: Double = 48_000

    let engine = TapEQEngine()
    private let defaults = UserDefaults.standard
    private var loading = true

    var allPresets: [Preset] { Self.builtInPresets + customPresets }
    var followsSystemOutput: Bool { selectedUID == nil }
    /// Device that receives the equalized sound: the chosen one or, by default, the current system output.
    var selectedDevice: OutputDevice? {
        if let selectedUID { return devices.first { $0.uid == selectedUID } }
        return devices.first { $0.id == systemOutputID }
    }
    var effectivePreamp: Double { preamp - (autoHeadroom ? max(0, maxBoost) : 0) }
    var maxBoost: Double { responseCurve(points: 96).map(\.db).max() ?? 0 }

    init() {
        load()
        refreshDevices()
        loading = false
        installListeners()
        parametersChanged()
        if wantsOn { start() }
    }

    // MARK: control

    func toggle() { isRunning ? stop() : start() }

    func start() {
        wantsOn = true
        guard let dev = selectedDevice else {
            errorMessage = String(localized: "The output device isn’t available. Connect it and try again.")
            return
        }
        do {
            try engine.start(outputUID: dev.uid)
            runningUID = dev.uid
            sampleRate = engine.sampleRate
            isRunning = true
            errorMessage = nil
            needsPermission = false
            parametersChanged()
        } catch {
            isRunning = false
            needsPermission = (error as? CoreAudioError)?.isTapFailure == true
            errorMessage = error.localizedDescription
        }
    }

    func stop(keepIntent: Bool = false) {
        engine.stop()
        isRunning = false
        runningUID = nil
        if !keepIntent { wantsOn = false }
    }

    private func restart() {
        guard !loading else { return }
        stop(keepIntent: true)
        start()
    }

    func apply(_ preset: Preset) {
        gains = preset.gains
        presetName = preset.name
        if preset.name == "flat" { preamp = 0 } // "Original" is the sound with no change at all
        save()
    }

    func setGain(_ value: Double, band: Int) {
        gains[band] = min(max(value, Self.range.lowerBound), Self.range.upperBound)
        presetName = allPresets.first { $0.gains == gains }?.name
    }

    func tone(_ t: ToneControl) -> Double {
        let w = t.weights
        return zip(gains, w).reduce(0) { $0 + $1.0 * $1.1 } / w.reduce(0, +)
    }

    /// Moves the control's bands keeping their relative shape (fine-tuning is preserved).
    func setTone(_ t: ToneControl, _ value: Double) {
        let delta = min(max(value, Self.range.lowerBound), Self.range.upperBound) - tone(t)
        var g = gains
        for (i, w) in t.weights.enumerated() where w > 0 {
            g[i] = min(max(((g[i] + delta * w) * 2).rounded() / 2, Self.range.lowerBound), Self.range.upperBound)
        }
        gains = g
        presetName = allPresets.first { $0.gains == gains }?.name
    }

    /// Anti-ducking gain applied right now (1 = none). Read by the UI to show "call detected".
    var callCompensationDB: Double { 20 * log10(Double(max(engine.processor.compGain.pointee, 1))) }

    func saveCustomPreset(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !Self.builtInPresets.contains(where: { $0.name == name }) else { return }
        customPresets.removeAll { $0.name == name }
        customPresets.append(Preset(name: name, gains: gains, isCustom: true))
        presetName = name
        save()
    }

    func deleteCustomPreset(_ p: Preset) {
        customPresets.removeAll { $0.name == p.name }
        if presetName == p.name { presetName = nil }
        save()
    }

    // MARK: DSP

    func filters(sampleRate fs: Double) -> [Biquad] {
        zip(Self.frequencies, gains).map { Biquad.peaking(freq: $0, gainDB: $1, q: Self.q, sampleRate: fs) }
    }

    /// Summed curve of all bands, 20 Hz to 20 kHz on a log scale.
    func responseCurve(points: Int) -> [(freq: Double, db: Double)] {
        let fs = sampleRate
        let fl = filters(sampleRate: fs).filter { !$0.isIdentity }
        return (0..<points).map { i in
            let f = 20 * pow(1000, Double(i) / Double(points - 1))
            return (f, fl.reduce(0) { $0 + $1.magnitudeDB(at: min(f, fs * 0.49), sampleRate: fs) })
        }
    }

    private func parametersChanged() {
        guard !loading else { return }
        engine.processor.update(filters: filters(sampleRate: sampleRate), preampDB: effectivePreamp, bypass: bypass,
                                duckCompensation: keepVolumeDuringCalls)
        save()
    }

    // MARK: devices

    func refreshDevices() {
        devices = OutputDevice.all().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        systemOutputID = OutputDevice.defaultOutputID()
    }

    private func installListeners() {
        var addr = address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(CA.system, &addr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
        var outAddr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &outAddr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
        var inAddr = address(kAudioHardwarePropertyDefaultInputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &inAddr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.enforceMicPolicy() }
        }
        enforceMicPolicy()
    }

    // MARK: microphone

    /// Headset mic = HFP profile = phone-quality sound (16 kHz, mono) for EVERYTHING. If the user asked,
    /// whenever macOS picks the headset mic as the default input, we switch to the Mac's.
    /// Apps that pick the headset mic explicitly in their own settings are not affected.
    /// Microphone that replaces the headset's: the chosen one, else the built-in (if the Mac has one), else the
    /// first non-Bluetooth one (USB, webcam, audio interface…). nil = no alternative.
    var callMic: InputDevice? {
        callMics.first { $0.uid == callMicUID } ?? callMics.first(where: \.isBuiltIn) ?? callMics.first
    }

    /// Only steps in when the default input is a Bluetooth headset mic: any other choice the user
    /// makes in System Settings is respected.
    private func enforceMicPolicy() {
        let inputs = InputDevice.all()
        callMics = inputs.filter { !$0.isBluetooth }
        guard avoidHeadsetMic, !loading,
              let current = inputs.first(where: { $0.id == InputDevice.defaultID }), current.isBluetooth,
              let replacement = callMic else { return }
        InputDevice.setDefault(replacement.id)
    }

    /// Explicit choice in the picker: applies right away, as long as the option is on.
    private func applyCallMic() {
        guard avoidHeadsetMic, !loading, let mic = callMic else { return }
        InputDevice.setDefault(mic.id)
    }

    private func devicesChanged() {
        refreshDevices()
        enforceMicPolicy() // newly connected headphones tend to become the default input
        let present = selectedDevice != nil
        if isRunning, present, let target = selectedDevice?.uid, target != runningUID {
            restart() // following the system: the user switched outputs (e.g. speakers → headphones)
            return
        }
        if isRunning && !present {
            stop(keepIntent: true)
            errorMessage = String(localized: "The output device disconnected. The equalizer turns back on when it reconnects.")
        } else if !isRunning && wantsOn && present {
            // BT often announces the device before it's ready; give it a moment before opening the stream.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, !self.isRunning, self.wantsOn, self.selectedDevice != nil else { return }
                self.start()
            }
        } else if isRunning, let dev = selectedDevice, dev.sampleRate != sampleRate, dev.sampleRate > 0 {
            restart() // BT profile changed (e.g. mic turned on → HFP 16 kHz)
        }
    }

    // MARK: persistence

    private struct Saved: Codable {
        var gains: [Double]; var preamp: Double; var autoHeadroom: Bool
        var presetName: String?; var customPresets: [Preset]; var selectedUID: String?; var wantsOn: Bool
        var keepVolumeDuringCalls: Bool? // optional: state saved before the option existed still decodes
        var avoidHeadsetMic: Bool?
        var callMicUID: String?
    }

    private func save() {
        guard !loading else { return }
        let s = Saved(gains: gains, preamp: preamp, autoHeadroom: autoHeadroom, presetName: presetName,
                      customPresets: customPresets, selectedUID: selectedUID, wantsOn: wantsOn,
                      keepVolumeDuringCalls: keepVolumeDuringCalls, avoidHeadsetMic: avoidHeadsetMic,
                      callMicUID: callMicUID)
        defaults.set(try? JSONEncoder().encode(s), forKey: "state.v1")
    }

    private func load() {
        // Earlier bundles migrate on first launch: "Equalizer" (com.vdeserto.equalizer, same format)
        // and version 1 "QCY Equalizer" (com.vdeserto.qcyequalizer, which pinned the QCY as output).
        let previous = UserDefaults(suiteName: "com.vdeserto.equalizer")
        if defaults.data(forKey: "state.v1") == nil, let prev = previous, let old = prev.data(forKey: "state.v1") {
            defaults.set(old, forKey: "state.v1")
            for key in ["AppleLanguages", "lastBluetoothUID", "lastBluetoothName"] {
                if let v = prev.object(forKey: key) { defaults.set(v, forKey: key) }
            }
        }
        let legacy = defaults.data(forKey: "state.v1") == nil
        guard let data = defaults.data(forKey: "state.v1") ?? UserDefaults(suiteName: "com.vdeserto.qcyequalizer")?.data(forKey: "state.v1"),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        if s.gains.count == Self.frequencies.count { gains = s.gains }
        preamp = s.preamp; autoHeadroom = s.autoHeadroom
        presetName = s.presetName.map { Self.legacyPresetIDs[$0] ?? $0 }
        customPresets = s.customPresets
        selectedUID = legacy ? nil : s.selectedUID // v1 pinned the QCY; the default now is to follow the system
        wantsOn = s.wantsOn
        keepVolumeDuringCalls = s.keepVolumeDuringCalls ?? true
        avoidHeadsetMic = s.avoidHeadsetMic ?? false
        callMicUID = s.callMicUID
    }
}
