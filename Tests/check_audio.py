from pathlib import Path
import array, math, wave
files = sorted((Path(__file__).parent / 'Samples').glob('*.wav'))
assert len(files)==5
for p in files:
    with wave.open(str(p),'rb') as w:
        a = array.array('h', w.readframes(w.getnframes()))
        dur = len(a)/w.getframerate()
        rms = math.sqrt(sum(x*x for x in a)/len(a))
        peak=max(map(abs,a))
        assert w.getsampwidth()==2 and w.getnchannels()==1 and 1.5 < dur < 12 and rms > 100
        print(f'{p.name}: {dur:.2f} s, {w.getframerate()} Hz, RMS {rms:.0f}, peak {peak}')
