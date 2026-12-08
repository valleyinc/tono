import CoreAudio
import Foundation
import os

/// Coeficientes normalizados de um biquad (a0 = 1).
struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    /// Filtro peaking da RBJ Audio EQ Cookbook.
    static func peaking(freq: Double, gainDB: Double, q: Double, sampleRate fs: Double) -> Biquad {
        guard gainDB != 0, fs > 0, freq < fs / 2 else { return Biquad() }
        let A = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * freq / fs
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha / A
        return Biquad(b0: (1 + alpha * A) / a0, b1: -2 * c / a0, b2: (1 - alpha * A) / a0,
                      a1: -2 * c / a0, a2: (1 - alpha / A) / a0)
    }

    /// Resposta em magnitude (dB) na frequência f.
    func magnitudeDB(at f: Double, sampleRate fs: Double) -> Double {
        let w = 2 * Double.pi * f / fs
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2)
        let dr = 1 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2)
        let mag = (nr * nr + ni * ni) / max(dr * dr + di * di, 1e-30)
        return 10 * log10(max(mag, 1e-30))
    }

    var isIdentity: Bool { b0 == 1 && b1 == 0 && b2 == 0 && a1 == 0 && a2 == 0 }
}

/// DSP em tempo real: cascata de biquads + pré-amplificação + soft clip.
///
/// A UI publica parâmetros novos em `pending*` sob lock; a thread de áudio só tenta pegar
/// o lock (`trylock`) — nunca bloqueia, nunca aloca. Se o lock estiver ocupado, aplica no próximo ciclo.
final class EQProcessor: @unchecked Sendable {
    static let maxBands = 16
    static let maxFrames = 8192

    private var lock = os_unfair_lock()
    private let pending = UnsafeMutablePointer<Biquad>.allocate(capacity: maxBands)
    private var pendingCount = 0
    private var pendingGain: Float = 1
    private var pendingBypass = false
    private var pendingDuckComp = true
    private var hasPending = false

    // estado exclusivo da thread de áudio
    private let live = UnsafeMutablePointer<Biquad>.allocate(capacity: maxBands)
    private var liveCount = 0
    private var liveGain: Float = 1
    private var liveBypass = false
    private var liveDuckComp = true
    // anti-ducking: energias médias do que escrevemos (pré) e do que o HAL deixou passar (pós), em 2 janelas
    private var slowPre = 0.0, slowPost = 0.0, fastPre = 0.0, fastPost = 0.0
    private var comp: Float = 1
    private let state = UnsafeMutablePointer<Double>.allocate(capacity: maxBands * 4) // z1,z2 por canal (L,R)
    private let scratchL = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames)
    private let scratchR = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames)

    /// Pico de saída do último bloco (lido pela UI para o medidor; corrida benigna).
    let peak = UnsafeMutablePointer<Float>.allocate(capacity: 2)
    /// Quantos ciclos de IO já rodaram (diagnóstico).
    let cycles = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    /// Ganho anti-ducking em uso (1 = nenhum). Lido pela UI.
    let compGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// Algum outro app está com microfone ligado (escrito pelo CallDetector). Sem isso não há ducking.
    let callActive = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    /// Últimas amostras de saída (mono, pós-EQ) para o analisador de espectro. A thread de áudio só
    /// escreve; a UI lê a janela mais recente sem lock (no pior caso, um quadro com amostras misturadas).
    static let scopeSize = 32_768 // potência de 2; ~0,7 s: cabe a janela da FFT + a latência do Bluetooth
    let scope = UnsafeMutablePointer<Float>.allocate(capacity: scopeSize)
    let scopeWrite = UnsafeMutablePointer<Int>.allocate(capacity: 1) // total de amostras já escritas
    /// Quadros entre escrever no scope e o som sair no aparelho (latência de saída). O analisador lê
    /// atrasado por isso, para a imagem bater com o que se ouve.
    var outputLatencyFrames = 0
    /// Taxa do device; o engine ajusta antes de iniciar o IO.
    var sampleRate: Double = 48_000
    static let maxCompensation: Float = 31.6 // +30 dB, o ducking padrão do macOS medido em chamadas

    init() {
        pending.initialize(repeating: Biquad(), count: Self.maxBands)
        live.initialize(repeating: Biquad(), count: Self.maxBands)
        state.initialize(repeating: 0, count: Self.maxBands * 4)
        peak.initialize(repeating: 0, count: 2)
        cycles.initialize(to: 0)
        compGain.initialize(to: 1)
        callActive.initialize(to: false)
        scope.initialize(repeating: 0, count: Self.scopeSize)
        scopeWrite.initialize(to: 0)
    }

    deinit {
        pending.deallocate(); live.deallocate(); state.deallocate()
        scratchL.deallocate(); scratchR.deallocate(); peak.deallocate(); cycles.deallocate(); compGain.deallocate(); callActive.deallocate()
        scope.deallocate(); scopeWrite.deallocate()
    }

    /// Chamado pela UI (qualquer thread que não seja a de áudio).
    func update(filters: [Biquad], preampDB: Double, bypass: Bool, duckCompensation: Bool = true) {
        let active = filters.filter { !$0.isIdentity }.prefix(Self.maxBands)
        os_unfair_lock_lock(&lock)
        for (i, f) in active.enumerated() { pending[i] = f }
        pendingCount = active.count
        pendingGain = Float(pow(10, preampDB / 20))
        pendingBypass = bypass
        pendingDuckComp = duckCompensation
        hasPending = true
        os_unfair_lock_unlock(&lock)
    }

    func reset() {
        os_unfair_lock_lock(&lock)
        state.update(repeating: 0, count: Self.maxBands * 4)
        slowPre = 0; slowPost = 0; fastPre = 0; fastPost = 0; comp = 1; compGain.pointee = 1
        os_unfair_lock_unlock(&lock)
    }

    // MARK: - Thread de áudio

    @inline(__always)
    private func pullPending() {
        guard os_unfair_lock_trylock(&lock) else { return }
        if hasPending {
            // Se a cascata mudou de tamanho, os estados deixam de corresponder: zera para evitar estalos grandes.
            if pendingCount != liveCount { state.update(repeating: 0, count: Self.maxBands * 4) }
            live.update(from: pending, count: pendingCount)
            liveCount = pendingCount
            liveGain = pendingGain
            liveBypass = pendingBypass
            liveDuckComp = pendingDuckComp
            hasPending = false
        }
        os_unfair_lock_unlock(&lock)
    }

    func process(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        pullPending()
        cycles.pointee &+= 1
        let outs = UnsafeMutableAudioBufferListPointer(output)
        guard outs.count > 0 else { return }
        let outCh0 = max(Int(outs[0].mNumberChannels), 1)
        let frames = min(Int(outs[0].mDataByteSize) / (MemoryLayout<Float>.size * outCh0), Self.maxFrames)
        guard frames > 0 else { return }

        readInput(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)), frames: frames)

        // Sem filtros e sem ganho = transparente de verdade: nem o limitador toca no sinal.
        if !liveBypass && (liveCount > 0 || liveGain != 1) {
            let g = liveGain
            for i in 0..<frames { scratchL[i] *= g; scratchR[i] *= g }
            for b in 0..<liveCount {
                filter(scratchL, frames, live[b], state + b * 4)
                filter(scratchR, frames, live[b], state + b * 4 + 2)
            }
            softClip(scratchL, frames)
            softClip(scratchR, frames)
        }

        var pl: Float = 0, pr: Float = 0
        for i in 0..<frames { pl = max(pl, abs(scratchL[i])); pr = max(pr, abs(scratchR[i])) }
        peak[0] = pl; peak[1] = pr

        var w = scopeWrite.pointee
        for i in 0..<frames { scope[w & (Self.scopeSize - 1)] = 0.5 * (scratchL[i] + scratchR[i]); w &+= 1 }
        scopeWrite.pointee = w

        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        compensateDucking(monitor: ins.count >= 2 ? ins[1] : nil, frames: frames)

        writeOutput(outs, frames: frames)
    }

    /// Anula o "ducking" que o macOS aplica aos outros apps durante chamadas (processamento de voz).
    ///
    /// O tap global (buffer 0) captura o áudio ANTES do ducking, mas o HAL abaixa a saída deste processo
    /// (~30 dB). O buffer 1 é um tap NÃO silenciado do próprio processo: mostra quanto do que escrevemos
    /// sobreviveu. A razão pré/pós é o ducking; aplicamos o inverso com amostras acima de 1,0 — o HAL
    /// trabalha em float, multiplica pelo ducking e o resultado volta ao nível original.
    /// Sobe devagar (300 ms) e desce rápido (20 ms): quando a chamada acaba, o ganho cai antes de estourar.
    private func compensateDucking(monitor: AudioBuffer?, frames: Int) {
        guard liveDuckComp, callActive.pointee, let monitor, let m = monitor.mData?.assumingMemoryBound(to: Float.self) else {
            // fim da chamada: o HAL avisa no mesmo instante em que solta o ducking → zera o ganho em um bloco
            if comp != 1 { rampGain(from: comp, to: 1, frames: frames); comp = 1; compGain.pointee = 1 }
            slowPre = 0; slowPost = 0; fastPre = 0; fastPost = 0
            return
        }
        var eS = 0.0
        for i in 0..<frames { let l = Double(scratchL[i]), r = Double(scratchR[i]); eS += l * l + r * r }
        eS /= Double(2 * frames)
        let mn = Int(monitor.mDataByteSize) / MemoryLayout<Float>.size
        var eM = 0.0
        for i in 0..<mn { let v = Double(m[i]); eM += v * v }
        eM /= Double(max(mn, 1))

        let g = Double(comp)
        let ePre = eS * g * g
        let dt = Double(frames) / sampleRate
        let aSlow = exp(-dt / 0.4), aFast = exp(-dt / 0.05)
        slowPre = slowPre * aSlow + ePre * (1 - aSlow); slowPost = slowPost * aSlow + eM * (1 - aSlow)
        fastPre = fastPre * aFast + ePre * (1 - aFast); fastPost = fastPost * aFast + eM * (1 - aFast)

        var target = comp
        if slowPre > 1e-6 { // só decide com sinal acima de −60 dBFS; no silêncio mantém o ganho
            let duck = slowPre / max(slowPost, 1e-12) // razão de potência
            target = duck > 1.6 ? min(Float(duck.squareRoot()), Self.maxCompensation) : 1
        }
        if fastPre > 1e-6 {
            // a chamada acabou: o pós voltou a subir muito antes do lento perceber → derruba já
            let fastDuck = fastPre / max(fastPost, 1e-12)
            if Double(comp * comp) > fastDuck * 4 { target = min(target, max(Float(fastDuck.squareRoot()), 1)) }
        }
        let tc = target > comp ? 0.3 : 0.02
        let next = target + (comp - target) * Float(exp(-dt / tc))
        rampGain(from: comp, to: next, frames: frames)
        comp = next
        compGain.pointee = next
    }

    @inline(__always)
    private func rampGain(from a: Float, to b: Float, frames: Int) {
        guard a != 1 || b != 1 else { return }
        let step = (b - a) / Float(frames)
        for i in 0..<frames { let g = a + step * Float(i); scratchL[i] *= g; scratchR[i] *= g }
    }

    @inline(__always)
    private func filter(_ x: UnsafeMutablePointer<Float>, _ n: Int, _ c: Biquad, _ z: UnsafeMutablePointer<Double>) {
        // Transposed Direct Form II em Double: estável mesmo em 31 Hz @ 48 kHz.
        var z1 = z[0], z2 = z[1]
        for i in 0..<n {
            let xin = Double(x[i])
            let y = c.b0 * xin + z1
            z1 = c.b1 * xin - c.a1 * y + z2
            z2 = c.b2 * xin - c.a2 * y
            x[i] = Float(y)
        }
        // evita denormais quando o áudio silencia
        z[0] = abs(z1) < 1e-25 ? 0 : z1
        z[1] = abs(z2) < 1e-25 ? 0 : z2
    }

    @inline(__always)
    private func softClip(_ x: UnsafeMutablePointer<Float>, _ n: Int) {
        // Linear até 0,95 (−0,45 dBFS); acima disso satura suavemente em direção a 1,0 (sem clipping duro).
        let t: Float = 0.95, k: Float = 1 - t
        for i in 0..<n {
            let a = abs(x[i])
            if a > t { x[i] = copysign(t + k * tanh((a - t) / k), x[i]) }
        }
    }

    private func readInput(_ ins: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard ins.count > 0, let d0 = ins[0].mData?.assumingMemoryBound(to: Float.self) else {
            scratchL.update(repeating: 0, count: frames); scratchR.update(repeating: 0, count: frames); return
        }
        let ch0 = max(Int(ins[0].mNumberChannels), 1)
        let avail0 = Int(ins[0].mDataByteSize) / (MemoryLayout<Float>.size * ch0)
        let n = min(frames, avail0)
        if ch0 >= 2 { // intercalado
            for i in 0..<n { scratchL[i] = d0[i * ch0]; scratchR[i] = d0[i * ch0 + 1] }
        } else if ins.count >= 2, let d1 = ins[1].mData?.assumingMemoryBound(to: Float.self) { // não intercalado
            let n1 = min(n, Int(ins[1].mDataByteSize) / MemoryLayout<Float>.size)
            for i in 0..<n { scratchL[i] = d0[i] }
            for i in 0..<n1 { scratchR[i] = d1[i] }
            if n1 < n { (scratchR + n1).update(repeating: 0, count: n - n1) }
        } else { // mono
            for i in 0..<n { scratchL[i] = d0[i]; scratchR[i] = d0[i] }
        }
        if n < frames {
            (scratchL + n).update(repeating: 0, count: frames - n)
            (scratchR + n).update(repeating: 0, count: frames - n)
        }
    }

    private func writeOutput(_ outs: UnsafeMutableAudioBufferListPointer, frames: Int) {
        for (bi, buf) in outs.enumerated() {
            guard let d = buf.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let ch = max(Int(buf.mNumberChannels), 1)
            let total = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
            d.update(repeating: 0, count: total)
            let n = min(frames, total / ch)
            if outs.count == 1 {
                if ch >= 2 {
                    for i in 0..<n { d[i * ch] = scratchL[i]; d[i * ch + 1] = scratchR[i] }
                } else {
                    for i in 0..<n { d[i] = 0.5 * (scratchL[i] + scratchR[i]) }
                }
            } else if bi < 2 {
                let src = bi == 0 ? scratchL : scratchR
                for i in 0..<n { d[i * ch] = src[i] }
            }
        }
    }
}
