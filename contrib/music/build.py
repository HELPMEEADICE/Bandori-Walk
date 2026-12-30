"""Only the four local stereo recordings are decoded. No Internet or metadata artwork."""
from pathlib import Path
import hashlib, json, math, re, subprocess
import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parent
SRC = ROOT.parents[1] / 'music'
OUT = ROOT / 'runtime'
OUT.mkdir(exist_ok=True)
# Half/double time is ambiguous. These metrical hypotheses were chosen from
# the onset lag peaks and their integer multiples. The repeat length is searched.
BPM = {'いつもの日常':120, 'おつかれさま!':128, 'デイタイム♪':94.5, 'ライブしよう!':140}
R = 44100

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def measure(file):
    job = subprocess.run(['ffmpeg','-hide_banner','-nostats','-i',str(file),'-map','0:a:0',
        '-af','ebur128=peak=true,silencedetect=n=-60dB:d=0.08','-f','null','-'],
        capture_output=True, check=True)
    txt = job.stderr.decode('utf8',errors='replace')
    summary = txt.split('Summary:')[-1]
    pairs = re.findall(r't:\s*([\d.]+).*?\bS:\s*(-?[\d.]+)\s+I:',txt)
    st = [(round(float(t),1),float(v)) for t,v in pairs if float(t)>=2.999 and float(v)>-70]
    stats = {k:float(re.search(r'\b'+k+r':\s*(-?[\d.]+)',summary)[1]) for k in ('I','LRA','Peak')}
    sil = list(zip(*[[float(v) for v in re.findall('silence_'+tag+r':\s*([\d.]+)',txt)]
                  for tag in ('start','end')]))
    return dict(lufs=stats['I'],lra_lu=stats['LRA'],dbtp=stats['Peak'],
                short_term_lufs_p05_p50_p95_max=np.percentile([v for t,v in st],[5,50,95,100]).round(2).tolist(),
                silence_60db_80ms=sil,short_term_s_lufs=st)

def rhythm(x,bpm):
    f,t,z=signal.stft(x.mean(1),R,nperseg=2048,noverlap=2048-441)
    spectrum=np.abs(z)
    novelty=np.maximum(np.diff(np.log1p(spectrum*5000),axis=1),0).mean(0)
    novelty-=novelty.mean()
    ac=signal.correlate(novelty,novelty,method='fft')[len(novelty)-1:]
    ac/=ac[0]
    peaks=signal.find_peaks(ac,distance=10)[0]
    peaks=peaks[(peaks>25)&(peaks<1600)]
    peaks=peaks[np.argsort(-ac[peaks])][:12]
    period=60/bpm
    lags=round(len(x)/R/period)
    # Search all full bars with at least 24 seconds of new material.
    # Normalize locally to avoid bias against late, faded repeats.
    template=x[int(1.52*R):int(1.99*R)].mean(1)
    score=[]
    for beats in range(4,lags,4):
        j=round(beats*period*R)
        if j<24*R or j+2*R>=len(x):
            continue
        chunk=x[j+int(1.52*R)-128:j+int(1.99*R)+128].mean(1)
        c=signal.correlate(chunk,template,'valid',method='fft')
        y=chunk.astype('float64')**2
        e=np.cumsum(np.r_[0,y])
        c/=np.sqrt(1e-14+(e[len(template):]-e[:-len(template)])*np.sum(template**2))
        off=int(np.argmax(c))-128
        score.append(dict(beats=beats,frames=j+off,offset_frames=off,r=round(float(c.max()),6)))
    # Prefer shortest complete period if two genuine repeats exist.
    score.sort(key=lambda s:s['beats'])
    best=next(s for s in score if s['r']>.99)
    power=(spectrum**2).mean(axis=1)
    bands=[0,80,250,1000,4000,8000,16000,22051]
    return dict(bpm=bpm,onset_acf_peaks_s_r=[[int(j)/100,round(float(ac[j]),4)] for j in peaks],
                repeat=best,top_repeat_candidates=sorted(score,key=lambda s:-s['r'])[:4],
                centroid_hz=round(float(power@f/power.sum()),1),
                power_band_edges_hz=bands,power_band_percent=(np.histogram(f,bins=bands,weights=power.astype('float64'))[0]*100/power.sum()).round(3).tolist())

def splice(x,lag):
    start=int(np.where(np.max(np.abs(x),axis=1)>1e-4)[0][0])
    cut=max(0,start-round(.035*R))
    # Measure the start of the release using matched 100 ms RMS windows.
    # For the second recording the original has a second full presentation.
    last=lag*((len(x)-2*R)//lag)
    env=[]
    for j in range(R,len(x)-last-R//10,R//10):
        pair=[np.linalg.norm(x[k:k+R//10]) for k in (j,j+last)]
        env.append(20*np.log10(max(pair[1],1e-10)/max(pair[0],1e-10)))
    fade=next(j for j in range(6,len(env)-4) if max(env[j:j+4])<-.3)
    release=round((R+last+fade*R//10)/R,3)
    span=round(.144*R)
    j=np.arange(round(1.76*R),round(1.98*R))
    m=x.mean(axis=1)
    j=j[(m[j]*m[j-1]<=0)&(m[j+lag]*m[j+lag-1]<=0)]
    metric=sum(np.max(np.abs(x[j+k]),axis=1) for k in [-1,0,lag-1,lag])
    a=int(j[np.argmin(metric)])
    b=a+lag
    head=x[a-span:a].astype('float64')
    tail=x[b-span:b].astype('float64')
    r=float(np.corrcoef(head.ravel(),tail.ravel())[0,1])
    assert r>.99
    # Unit-power blend corrected for the covariance of the two synchronous
    # streams. Plain cosine/sine mixing would add about 3 dB at the midpoint.
    theta=np.linspace(0,math.pi/2,span)[:,None]
    u,v=np.cos(theta),np.sin(theta)
    mix=(tail*u+head*v)/np.sqrt(1+2*r*u*v)
    out=x[cut:b].copy()
    out[-span:]=mix
    out[:441]*=np.sin(np.linspace(0,math.pi/2,441)[:,None])**2
    assert np.max(np.abs(out))<1
    return out,dict(first_signal_s=round(start/R,6),trim_frames=cut,original_release_s=release,
                    original_loop_s=[round(a/R,6),round(b/R,6)],crossfade_frames=span,
                    crossfade_r=round(r,7),loop_start=a-cut,loop_end=b-cut)

def main():
    info=[]
    files=sorted(SRC.glob('*.mp3'))
    assert {p.stem for p in files}==set(BPM)
    for i,f in enumerate(files,1):
        title=f.stem
        x,r=sf.read(f,dtype='float32')
        assert r==R and x.shape[1]==2
        analysis=rhythm(x,BPM[title])
        out,splice_data=splice(x,analysis['repeat']['frames'])
        dst=OUT/('track_%02d.wav'%i)
        sf.write(dst,out,R,subtype='PCM_16')
        source=measure(f)
        runtime=measure(dst)
        data=dict(title=title,source_sha256=sha(f),wav_sha256=sha(dst),rate=R,channels=2,
                  source_frames=len(x),source_s=round(len(x)/R,6),source=source,runtime=runtime,
                  rhythm_and_spectrum=analysis,edit=splice_data)
        name=dst.stem+'.json'
        (ROOT/name).write_text(json.dumps(data,ensure_ascii=False,indent=1),encoding='utf8')
        info.append(dict(file=dst.name,title=title,duration=len(out)/R,lufs=runtime['lufs'],
                        loop_start=splice_data['loop_start'],loop_end=len(out),rate=R))
        print(info[-1],analysis['repeat'],splice_data,flush=True)
    (OUT/'tracks.json').write_text(json.dumps(info,ensure_ascii=False,indent=2),encoding='utf8')
if __name__=='__main__':
    main()
