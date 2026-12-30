"""Create short original, nonmusical alerts and a loopable noise bed."""
import math, random, wave
from array import array
from pathlib import Path
dest = Path("App/Audio")
dest.mkdir(exist_ok=True)
rate = 22050
rng = random.Random(170)
for name in ("Pulse", "Beacon", "Noise"):
    samples = array("h")
    for i in range(8*rate):
        t=i/rate
        phase=t % (0.45 if name=="Pulse" else 1.1)
        if name=="Noise":
            v = rng.uniform(-0.18,0.18)
        else:
            edge = max(0,min(1,phase*90,(0.26-phase)*40))
            v = 0.48 * edge * math.sin(math.tau*(860 if name=="Pulse" else 540)*t)
        samples.append(round(32767*v))
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(samples.tobytes())
