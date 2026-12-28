"""Generate original mono PCM Foley, 24 kHz. No plug-ins or network."""
from pathlib import Path
import wave, random, math, array
out=Path(__file__).resolve().parents[1]/'工程'/'assets'/'audio'
out.mkdir(parents=True,exist_ok=True)
rate=24000
rng=random.Random(1045)
def write(name,duration,fn):
    n=round(duration*rate)
    y=array.array('h')
    low=0
    mid=0
    for i in range(n):
        t=i/rate
        q=rng.uniform(-1,1)
        low=low*.981+q*.019
        mid=mid*.69+q*.31
        a=fn(t,low,mid,q)
        y.append(round(max(-1,min(1,a))*32760))
    with wave.open(str(out/(name+'.wav')),'wb') as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(rate);f.writeframes(y.tobytes())
    print(name,n,min(y),max(y))
def osc(u):return math.sin(math.tau*u)
def curve(t,width):return math.sin(math.pi*min(1,max(0,t/width)))**2
write('LabAir',6.,lambda t,l,m,r: .074*osc(60*t)+.035*osc(120*t+.062*osc(t/6))+.018*osc(240*t)+.36*l*curve(t,6.)+.032*m*curve(t,6.))
write('IndexClick',.1,lambda t,l,m,r: min(t*2200,1)*(.32*m+.20*osc(1160*t)+.14*osc(622*t)) * math.exp(-83*t))
write('Detent',.065,lambda t,l,m,r: (.64*m+.31*osc(384*t)+.12*osc(1125*t))*math.exp(-121*t)*min(1,t*1700))
write('Accept',.32,lambda t,l,m,r: min(t*130,1)*(.21*osc(660*t)+.13*osc(990*t)+.042*osc(1318*t))*math.exp(-14*t))
write('Scale',4.,lambda t,l,m,r: curve(t,4.)*(.056*osc(138*t+35*t*t)+.047*osc(184*t+17*t*t)+.32*l+.048*m)+curve(t-2.4,1.6)*(.061*osc(554*t)+.044*osc(831*t)))

# 每个声音单独合成，便于调整音量、音高和空间位置。
def knock(t,hz,width):
    return 0 if t<0 else min(t*1500,1)*math.exp(-t/width)*(.21*osc(hz*t)+.095*osc(1.57*hz*t))
write('Shutter',.56,lambda t,l,m,r:curve(t,.51)*(.10*m+.05*osc(104*t+57*t*t)) + knock(t-.46,225,.024))
write('Insert',.21,lambda t,l,m,r:knock(t,396,.019)+knock(t-.063,257,.032)+.15*m*math.exp(-42*t))
write('Acquire',.32,lambda t,l,m,r:knock(t,525,.035)+knock(t-.102,787.5,.04))
write('Layer',.21,lambda t,l,m,r:knock(t,442,.05)*.63+.032*osc(885*t)*curve(t,.2))
write('Vent',4.,lambda t,l,m,r:curve(t,4.)*(.27*l+.061*m+.024*osc(88*t+1.8*osc(.25*t))))
