import CoreAudio
import Foundation
import Observation

/// Controles simples para quem não quer mexer em 10 bandas. Cada um move várias bandas com pesos,
/// então convivem com o ajuste fino: o valor exibido é a média ponderada das bandas que ele cobre.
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

/// Preset embutido: `name` é um identificador estável ("bassBoost"), exibido traduzido.
/// Preset do usuário: `name` é o texto que ele digitou, exibido como está.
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
    nonisolated static let q = 1.41 // ~1 oitava por banda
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

    /// Nomes da versão 1 (QCY Equalizer, em português) → identificadores atuais.
    private static let legacyPresetIDs = [
        "Flat": "flat", "Graves+": "bassBoost", "Super Graves": "bassMax", "Agudos+": "trebleBoost",
        "Loudness": "loudness", "Vocal": "vocal", "Podcast": "podcast", "Rock": "rock", "Pop": "pop",
        "Eletrônica": "electronic", "Hip-Hop": "hipHop", "Jazz": "jazz", "Clássica": "classical",
    ]

    // MARK: estado publicado
    var gains: [Double] = Array(repeating: 0, count: frequencies.count) { didSet { parametersChanged() } }
    var preamp: Double = 0 { didSet { parametersChanged() } }   // dB, ajuste manual
    var autoHeadroom = true { didSet { parametersChanged() } }  // desconta o maior boost para não distorcer
    var bypass = false { didSet { parametersChanged() } }       // A/B rápido sem desligar o tap
    var presetName: String? = "flat"
    var customPresets: [Preset] = []
    var devices: [OutputDevice] = []
    var selectedUID: String? { didSet { if oldValue != selectedUID { save(); if wantsOn { restart() } } } } // nil = seguir a saída do sistema
    private(set) var systemOutputID = OutputDevice.defaultOutputID()
    private var runningUID: String?
    private(set) var isRunning = false
    var wantsOn = false { didSet { save() } }                   // o usuário quer o EQ ligado (religa ao reconectar)
    var keepVolumeDuringCalls = true { didSet { parametersChanged() } } // anula o ducking das chamadas (WhatsApp, FaceTime…)
    var avoidHeadsetMic = false { didSet { save(); enforceMicPolicy() } } // nunca deixa o mic do fone ser a entrada padrão
    var callMicUID: String? { didSet { save(); applyCallMic() } }      // nil = automático (embutido, senão o 1º não-Bluetooth)
    private(set) var callMics: [InputDevice] = []                     // microfones que não derrubam o fone para HFP
    var errorMessage: String?
    private(set) var needsPermission = false                           // o tap foi recusado (permissão)
    private(set) var sampleRate: Double = 48_000

    let engine = TapEQEngine()
    private let defaults = UserDefaults.standard
    private var loading = true

    var allPresets: [Preset] { Self.builtInPresets + customPresets }
    var followsSystemOutput: Bool { selectedUID == nil }
    /// Aparelho que recebe o som equalizado: o escolhido ou, por padrão, a saída atual do sistema.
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

    // MARK: controle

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
        if preset.name == "flat" { preamp = 0 } // "Original" é o som sem nenhuma alteração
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

    /// Move as bandas do controle mantendo o formato relativo entre elas (o ajuste fino é preservado).
    func setTone(_ t: ToneControl, _ value: Double) {
        let delta = min(max(value, Self.range.lowerBound), Self.range.upperBound) - tone(t)
        var g = gains
        for (i, w) in t.weights.enumerated() where w > 0 {
            g[i] = min(max(((g[i] + delta * w) * 2).rounded() / 2, Self.range.lowerBound), Self.range.upperBound)
        }
        gains = g
        presetName = allPresets.first { $0.gains == gains }?.name
    }

    /// Ganho anti-ducking aplicado agora (1 = nenhum). Lido pela UI para mostrar "chamada detectada".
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

    /// Curva somada de todas as bandas, de 20 Hz a 20 kHz em escala log.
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

    // MARK: dispositivos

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

    // MARK: microfone

    /// Microfone do fone = perfil HFP = som de telefone (16 kHz, mono) para TUDO. Se o usuário pediu,
    /// sempre que o macOS escolher o mic do fone como entrada padrão, trocamos pelo do Mac.
    /// Apps que escolhem o mic do fone explicitamente nas próprias configurações não são afetados.
    /// Microfone que substitui o do fone: o escolhido, senão o embutido (se o Mac tiver), senão o primeiro
    /// que não seja Bluetooth (USB, webcam, interface de áudio…). nil = não há alternativa.
    var callMic: InputDevice? {
        callMics.first { $0.uid == callMicUID } ?? callMics.first(where: \.isBuiltIn) ?? callMics.first
    }

    /// Só intervém quando a entrada padrão é o mic de um fone Bluetooth: qualquer outra escolha do
    /// usuário nos Ajustes do Sistema é respeitada.
    private func enforceMicPolicy() {
        let inputs = InputDevice.all()
        callMics = inputs.filter { !$0.isBluetooth }
        guard avoidHeadsetMic, !loading,
              let current = inputs.first(where: { $0.id == InputDevice.defaultID }), current.isBluetooth,
              let replacement = callMic else { return }
        InputDevice.setDefault(replacement.id)
    }

    /// Escolha explícita no seletor: aplica já, desde que a opção esteja ligada.
    private func applyCallMic() {
        guard avoidHeadsetMic, !loading, let mic = callMic else { return }
        InputDevice.setDefault(mic.id)
    }

    private func devicesChanged() {
        refreshDevices()
        enforceMicPolicy() // fone recém-conectado costuma virar a entrada padrão
        let present = selectedDevice != nil
        if isRunning, present, let target = selectedDevice?.uid, target != runningUID {
            restart() // seguindo o sistema: o usuário trocou de saída (ex.: de alto-falantes para fone)
            return
        }
        if isRunning && !present {
            stop(keepIntent: true)
            errorMessage = String(localized: "The output device disconnected. The equalizer turns back on when it reconnects.")
        } else if !isRunning && wantsOn && present {
            // BT costuma anunciar o device antes de estar pronto; dá um respiro antes de abrir o stream.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, !self.isRunning, self.wantsOn, self.selectedDevice != nil else { return }
                self.start()
            }
        } else if isRunning, let dev = selectedDevice, dev.sampleRate != sampleRate, dev.sampleRate > 0 {
            restart() // perfil BT mudou (ex.: microfone ligou → HFP 16 kHz)
        }
    }

    // MARK: persistência

    private struct Saved: Codable {
        var gains: [Double]; var preamp: Double; var autoHeadroom: Bool
        var presetName: String?; var customPresets: [Preset]; var selectedUID: String?; var wantsOn: Bool
        var keepVolumeDuringCalls: Bool? // opcional: estados salvos antes da opção existir continuam decodificando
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
        // Bundles anteriores migram na primeira abertura: "Equalizer" (com.vdeserto.equalizer, mesmo formato)
        // e a versão 1 "QCY Equalizer" (com.vdeserto.qcyequalizer, que fixava o QCY como saída).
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
        selectedUID = legacy ? nil : s.selectedUID // v1 fixava o QCY; agora o padrão é seguir o sistema
        wantsOn = s.wantsOn
        keepVolumeDuringCalls = s.keepVolumeDuringCalls ?? true
        avoidHeadsetMic = s.avoidHeadsetMic ?? false
        callMicUID = s.callMicUID
    }
}
