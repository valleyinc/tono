import CoreAudio
import Foundation

/// `QCYEqualizer --selftest`: valida o DSP e abre o pipeline real por 2 s no fone selecionado.
enum SelfTest {
    static func run() -> Int32 {
        var ok = true
        func expect(_ c: Bool, _ msg: String) { print(c ? "  ✓ \(msg)" : "  ✗ \(msg)"); ok = ok && c }

        print("DSP")
        for (f, g) in [(31.0, 6.0), (1000, -9), (16000, 12)] {
            let b = Biquad.peaking(freq: f, gainDB: g, q: EQModel.q, sampleRate: 48_000)
            let m = b.magnitudeDB(at: f, sampleRate: 48_000)
            expect(abs(m - g) < 0.01, "peaking \(Int(f)) Hz \(g) dB → \(String(format: "%.3f", m)) dB no centro")
        }
        // senoide 1 kHz com +6 dB em 1 kHz deve sair ~2x (antes do soft clip)
        let p = EQProcessor()
        p.update(filters: [Biquad.peaking(freq: 1000, gainDB: 6, q: 1.41, sampleRate: 48_000)], preampDB: 0, bypass: false)
        let n = 4096
        var inBuf = [Float](repeating: 0, count: n * 2), outBuf = [Float](repeating: 0, count: n * 2)
        for i in 0..<n { let v = 0.2 * Float(sin(2 * Double.pi * 1000 * Double(i) / 48_000)); inBuf[2 * i] = v; inBuf[2 * i + 1] = v }
        inBuf.withUnsafeMutableBytes { ib in outBuf.withUnsafeMutableBytes { ob in
            var il = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(ib.count), mData: ib.baseAddress))
            var ol = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(ob.count), mData: ob.baseAddress))
            p.process(input: &il, output: &ol)
        } }
        let tail = stride(from: n, to: 2 * n, by: 2).map { abs(outBuf[$0]) }.max()!
        expect(abs(tail - 0.399) < 0.01, "senoide 0,2 @1 kHz com +6 dB → pico \(String(format: "%.3f", tail)) (esperado ≈0,399)")

        // "Original": bandas em 0 e pré-amp 0 → saída idêntica à entrada, inclusive picos em 0 dBFS
        let flat = EQProcessor()
        flat.update(filters: EQModel.frequencies.map { Biquad.peaking(freq: $0, gainDB: 0, q: EQModel.q, sampleRate: 48_000) },
                    preampDB: 0, bypass: false)
        var hot = [Float](repeating: 0, count: n * 2), hotOut = hot
        for i in 0..<(n * 2) { hot[i] = Float(sin(Double(i) * 0.37)) * (i % 7 == 0 ? 1.0 : 0.9) }
        hot.withUnsafeMutableBytes { ib in hotOut.withUnsafeMutableBytes { ob in
            var il = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(ib.count), mData: ib.baseAddress))
            var ol = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(ob.count), mData: ob.baseAddress))
            flat.process(input: &il, output: &ol)
        } }
        expect(hot == hotOut, "Original é transparente: saída idêntica à entrada (picos em 0 dBFS intactos)")

        print("Dispositivos")
        let devs = OutputDevice.all()
        for d in devs { print("  • \(d.name) [\(d.uid)] \(Int(d.sampleRate)) Hz\(d.isBluetooth ? " BT" : "")") }
        guard let target = devs.first(where: { $0.id == OutputDevice.defaultOutputID() }) ?? devs.first else { print("  ✗ nenhuma saída"); return 1 }
        print("  processo próprio no HAL: \(CA.ownProcessObject().map(String.init) ?? "não encontrado")")

        print("Pipeline real em \(target.name) (2 s)")
        let engine = TapEQEngine()
        do {
            try engine.start(outputUID: target.uid)
            let ping = Process()
            ping.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            ping.arguments = ["-v", "0.3", "/System/Library/Sounds/Ping.aiff"]
            try? ping.run()
            var maxPeak: Float = 0
            let end = Date().addingTimeInterval(2)
            while Date() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                maxPeak = max(maxPeak, engine.processor.peak[0], engine.processor.peak[1])
            }
            print("  pico capturado do sistema: \(String(format: "%.4f", maxPeak))\(maxPeak == 0 ? " (silêncio — permissão de captura de áudio pendente?)" : "")")
            for line in engine.diagnostics() { print("  · \(line)") }
            let lat = engine.processor.outputLatencyFrames
            print("  · latência de saída: \(lat) quadros (\(Int(Double(lat) / engine.sampleRate * 1000)) ms) — o espectro atrasa isso")
            let tapRate = engine.tapSampleRate()
            expect(tapRate == engine.sampleRate, "captura na taxa do aparelho (\(Int(tapRate)) Hz): sem reamostragem")
            let cycles = engine.processor.cycles.pointee
            expect(cycles > 10, "IOProc rodando: \(cycles) ciclos a \(Int(engine.sampleRate)) Hz")
            engine.stop()
        } catch {
            expect(false, "start: \(error.localizedDescription)")
        }
        print(ok ? "TUDO OK" : "FALHOU")
        return ok ? 0 : 1
    }
}
