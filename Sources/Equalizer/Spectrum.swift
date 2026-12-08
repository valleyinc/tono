import Accelerate
import Foundation
import QuartzCore

/// Spectrum analyzer for the UI: a 2048-point FFT (~46 ms) over the samples leaving the device
/// *right now* (read behind by the output latency), reduced to log-spaced bands (20 Hz–20 kHz),
/// with a +3 dB/octave tilt (pink-ish music looks flat). Instant attack and fast decay:
/// the bars follow the beat.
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

    /// Updates `levels` (dB) from the processor buffer. Call once per display frame.
    func update(from p: EQProcessor, sampleRate fs: Double, active: Bool) {
        // "playing now" position: what was written `latency` frames ago, interpolated by the clock
        // between IO blocks (otherwise the picture jumps in buffer-sized steps)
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
        // scale: vDSP real FFT is ×2; Hann window coherent gain 0.5 → amplitude = mag / (n/2) / 0.5 / 2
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
            let tilt = Float(3 * log2(fc / 1000)) // +3 dB/octave around 1 kHz
            let db = max(20 * log10(max(m * scale, 1e-9)) + tilt, Self.floorDB)
            // rises instantly, falls fast (~90 dB/s at 60 fps): follows the beat without jitter
            levels[b] = db > levels[b] ? levels[b] + (db - levels[b]) * 0.85 : max(db, levels[b] - 1.5)
        }
    }

    private func decay(fast: Bool) {
        for b in 0..<Self.bands { levels[b] = max(levels[b] - (fast ? 3 : 1), Self.floorDB) }
    }
}
