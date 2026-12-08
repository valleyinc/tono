import Accelerate
import Foundation
import QuartzCore

/// Analisador de espectro para a UI: FFT de 2048 pontos (~46 ms) sobre as amostras que estão saindo
/// no aparelho *agora* (lidas atrasadas pela latência de saída), reduzida a faixas em escala log
/// (20 Hz–20 kHz), com inclinação de +3 dB/oitava (música "rosa" aparece reta). Ataque imediato e
/// queda rápida: as barras acompanham a batida.
final class SpectrumAnalyzer {
    static let bands = 160
    static let floorDB: Float = -90

    private let n = 2048
    private let fft: vDSP.FFT<DSPSplitComplex>
    private var window: [Float]
    private var frame: [Float]
    private var re: [Float], im: [Float], mags: [Float]
    private(set) var levels: [Float] = Array(repeating: SpectrumAnalyzer.floorDB, count: SpectrumAnalyzer.bands)
    private var lastWrite = -1
    private var lastWriteTime: CFTimeInterval = 0

    init() {
        fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        frame = .init(repeating: 0, count: n)
        re = .init(repeating: 0, count: n / 2); im = re; mags = re
    }

    /// Atualiza `levels` (dB) a partir do buffer do processador. Chame a cada quadro de tela.
    func update(from p: EQProcessor, sampleRate fs: Double, active: Bool) {
        // posição "tocando agora": o que foi escrito há `latência` quadros, interpolado pelo relógio
        // entre um bloco de IO e outro (senão a imagem anda aos saltos de buffer)
        let w = p.scopeWrite.pointee
        let now = CACurrentMediaTime()
        if w != lastWrite { lastWrite = w; lastWriteTime = now }
        let elapsed = min(Int((now - lastWriteTime) * fs), 2048)
        let end = w + elapsed - p.outputLatencyFrames
        guard active, end >= n, now - lastWriteTime < 0.25 else { decay(fast: true); return }
        let mask = EQProcessor.scopeSize - 1
        for i in 0..<n { frame[i] = p.scope[(end - n + i) & mask] }
        vDSP.multiply(frame, window, result: &frame)

        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                frame.withUnsafeBufferPointer { fp in
                    fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mags)
            }
        }
        // escala: FFT real do vDSP sai ×2; janela Hann tem ganho coerente 0,5 → amplitude = mag / (n/2) / 0,5 / 2
        let scale = 1 / Float(n) * 2
        let binHz = fs / Double(n)
        for b in 0..<Self.bands {
            let f0 = 20 * pow(1000, Double(b) / Double(Self.bands))
            let f1 = 20 * pow(1000, Double(b + 1) / Double(Self.bands))
            let fc = sqrt(f0 * f1)
            var lo = Int(f0 / binHz), hi = Int(ceil(f1 / binHz))
            lo = min(max(lo, 1), n / 2 - 1); hi = min(max(hi, lo + 1), n / 2)
            var m: Float = 0
            for k in lo..<hi { m = max(m, mags[k]) }
            let tilt = Float(3 * log2(fc / 1000)) // +3 dB/oitava em torno de 1 kHz
            let db = max(20 * log10(max(m * scale, 1e-9)) + tilt, Self.floorDB)
            // sobe na hora, desce rápido (~90 dB/s a 60 fps): segue a batida sem tremer
            levels[b] = db > levels[b] ? levels[b] + (db - levels[b]) * 0.85 : max(db, levels[b] - 1.5)
        }
    }

    private func decay(fast: Bool) {
        for b in 0..<Self.bands { levels[b] = max(levels[b] - (fast ? 3 : 1), Self.floorDB) }
    }
}
