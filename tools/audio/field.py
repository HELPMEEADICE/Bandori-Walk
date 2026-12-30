"""Make independent wind, rain, insect, traffic and building layers for the campus mixer."""
from pathlib import Path
import numpy as np, scipy.signal as sig, soundfile as sf, json, subprocess, re
rng=np.random.default_rng(122)
rate=32000
out=Path("assets/audio/field")
def noise(t,lo,hi):
    x=sig.sosfilt(sig.butter(3,[lo,hi],fs=rate,btype='band',output='sos'),rng.normal(size=len(t)))
    return x/x.std()
def measure(x):
    p=subprocess.run(['ffmpeg','-hide_banner','-f','f32le','-ar',str(rate),'-ac',str(x.shape[1] if x.ndim==2 else 1),'-i','-','-af','ebur128=peak=true','-f','null','-'],input=x.astype('f').tobytes(),capture_output=True)
    return float(re.findall(rb'I:\s+(-?[\d.]+) LUFS',p.stderr)[-1])
def export(key,x):
    if key in ('birds','train'):
        n=int(rate*(2.2 if key=='train' else .18))
        x[-n:]*=np.linspace(1,0,n)
        x[:1000]*=np.linspace(0,1,1000)
    else:
        n=rate
        a=np.linspace(0,np.pi/2,n)
        if x.ndim==2:a=a[:,None]
        x[-n:]=x[-n:]*np.cos(a)+x[:n]*np.sin(a)
        x=x[n:]
    x*=min(10**((-23-measure(x))/20),.87/np.max(abs(x)))
    sf.write(out/(key+'.bw'),x,rate,format='WAV',subtype='PCM_16')
    print(key,measure(x))
def drops(t,frequency):
    x=t*0
    for i in rng.integers(0,len(t)-5000,int(frequency*t[-1])):
        a=t[:5000]
        f=rng.uniform(360,1400)
        x[i:i+len(a)]+=rng.uniform(.08,1)**2*(np.sin(6.283*f*a*(1+a*2.7))*np.exp(-a*58)+noise(a,900,6500)*np.exp(-a*205)*1.3)*(1-np.exp(-a*1500))
    return x
for key,file in json.loads(Path('tools/audio/field.json').read_text()).items():
    x,s=sf.read(Path('.work/audio')/file)
    x=sig.resample_poly(x,rate,s,axis=0)
    if key not in ('rain','traffic'):x=x.mean(axis=1)
    if key=='traffic':x=x[rate*2:]
    if key=='night':
        t=np.arange(len(x))/rate
        for hz,r in [(3680,3.2),(4420,2.55)]:
            x+=x.std()*1.1*np.sin(6.283*hz*t+np.sin(t*170))*(.5+.5*np.cos(6.283*r*t))**5*(.5+.5*np.sin(6.283*24*t))**2*(.5+.5*np.sin(t*r))
    if key=='train':
        t=np.arange(len(x))/rate
        x+=x.std()*.9*noise(t,170,1200)*np.exp(-np.mod(t,.49)*37)*np.sin(t*np.pi/t[-1])**2
    export(key,x)
t=np.arange(rate*17)/rate
def wind():
    return (.8+.24*np.sin(t*1.14)+.19*np.sin(t*1.93))*(noise(t,48,355)+.17*noise(t,230,1300))
export('wind',np.stack([wind(),wind()],axis=-1))
export('vent',noise(t,66,330)+.17*noise(t,550,2200)+.32*np.sin(t*2*np.pi*100)+.14*np.sin(t*2*np.pi*149.8))
export('room',np.stack([noise(t,80,860)+.1*noise(t,1250,4300) for _ in range(2)],axis=-1))
export('drip',drops(t,6))
export('runoff',drops(t,108)+noise(t,260,2450)*.12)
export('grass',noise(t,2700,9600)*(.15+.85*(.5+.5*np.sin(t*3+np.sin(t*4.4)))**3)*np.abs(noise(t,2,60)))
