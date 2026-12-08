"""Measures how much a PipeWire sink changes a tone: plays a sine into SINK and records FAKE speakers' monitor.
Usage: python3 probe.py <sink-node-name> <freq-hz>   → prints the level in dBFS."""
import math, os, struct, subprocess, sys, tempfile, time, wave

sink, freq = sys.argv[1], float(sys.argv[2])
rate, secs, amp = 48000, 1.5, 0.1
tmp = tempfile.mkdtemp()
src, rec = os.path.join(tmp, "tone.wav"), os.path.join(tmp, "rec.wav")
with wave.open(src, "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
    w.writeframes(b"".join(struct.pack("<hh", s, s) for s in
                           (int(amp * 32767 * math.sin(2 * math.pi * freq * i / rate)) for i in range(int(rate * secs)))))
recorder = subprocess.Popen(["pw-record", "--target", "fake_speakers", "-P", "stream.capture.sink=true",
                             "--rate", str(rate), "--channels", "2", "--format", "s16", rec])
time.sleep(0.4)
subprocess.run(["pw-play", "--target", sink, src], check=True)
time.sleep(0.3)
recorder.terminate(); recorder.wait()
with wave.open(rec) as w:
    data = w.readframes(w.getnframes())
samples = struct.unpack("<%dh" % (len(data) // 2), data)
mid = samples[len(samples) // 4: 3 * len(samples) // 4]          # skip fade-in/out
rms = math.sqrt(sum(s * s for s in mid) / max(len(mid), 1)) / 32767 * math.sqrt(2)  # sine peak from RMS
print("%.2f" % (20 * math.log10(rms) if rms else -120.0))
