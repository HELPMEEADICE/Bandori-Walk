"""Measure sample alignment through WAV loop points in a live Godot capture.

Find the two sides independently. Search for candidate pairs instead of relying
on song order or wall-clock scheduling. All lags reported in 44.1 kHz frames.
"""
import argparse, json, math
from pathlib import Path
import numpy as np
from scipy import signal
import soundfile as sf

HERE=Path(__file__).resolve().parent
R=44100

def match(y,x):
    """Normalized cross-correlation. Ignore silent windows and DC."""
    z=x-np.mean(x)
    raw=signal.correlate(y,z,'valid',method='fft')
    l=len(x)
    c1=np.cumsum(np.r_[0.,y])
    c2=np.cumsum(np.r_[0.,y*y])
    eng=(c2[l:]-c2[:-l])-(c1[l:]-c1[:-l])**2/l
    return raw/np.sqrt(np.maximum(eng,1e-8)*np.sum(z*z))

def lagrange_peak(y,i):
    if not 0<i<len(y)-1:return float(i)
    a,b,c=y[i-1:i+2]
    return float(i)+float(np.clip((a-c)/2/(a-2*b+c+1e-24),-.5,.5))

def scan(row,y):
    x,r=sf.read(HERE/'runtime'/row['file'])
    assert r==R
    x=x.mean(1)
    a,b=row['loop_start'],row['loop_end']
    # Coarse prediction accepts 300 ms of missing material or extra silence.
    left=match(y,x[b-R:b-R//5])
    right=match(y,x[a+R//5:a+R])
    candidates=signal.find_peaks(left,distance=R//3)[0]
    choices=[]
    for i in candidates[np.argsort(-left[candidates])[:24]]:
        start=max(0,i+R+R//5-R*3//10)
        stop=min(len(right),i+R+R//5+R*3//10)
        if start>=stop:continue
        j=start+int(np.argmax(right[start:stop]))
        choices.append((left[i]+right[j],i,j))
    if not choices:return dict(title=row['title'],identified=False)
    _,i,j=max(choices)
    edge1=lagrange_peak(left,i)+R
    edge2=lagrange_peak(right,j)-R//5
    # Short probes on each side detect inserted/dropped samples and estimate
    # the actual resampler drift, independent of the project's mixer rate.
    probes=[]
    for center in (-.85,-.55,-.25,-.09,.09,.25,.55,.85):
        offset=round(center*R)-R//16
        p=round(edge1 if center<0 else edge2)+offset
        k=(b if center<0 else a)+offset
        ref=x[k:k+R//8]
        if p<256 or p+len(ref)+256>len(y):continue
        c=match(y[p-256:p+len(ref)+256],ref)
        peak=int(np.argmax(c))
        est=p-256+lagrange_peak(c,peak)-offset
        gain=float(c[peak])*np.linalg.norm(y[round(est)+offset:round(est)+offset+len(ref)])/np.linalg.norm(ref)
        probes.append(dict(center_s=center,predicted_boundary=round(est,4),corr=round(float(c[peak]),6),
                           gain_db=round(float(20*np.log10(max(gain,1e-9))),3)))
    result=dict(title=row['title'],identified=bool(left[i]>.55 and right[j]>.55 and len(probes)==8),
                coarse_boundary_s=round(edge1/R,5),before_corr=round(float(left[i]),6),
                after_corr=round(float(right[j]),6),coarse_delta_frames=round(edge2-edge1,4),
                probes=probes)
    if not result['identified']:return result
    fits=[]
    for side in (probes[:4],probes[4:]):
        fits.append(np.polyfit([a['center_s'] for a in side],[a['predicted_boundary'] for a in side],1))
    shift=fits[1][1]-fits[0][1]
    anchor=round(fits[0][1])
    ref=np.r_[x[b-R//50:b],x[a:a+R//50]]
    captured=y[anchor-R//50:anchor+R//50]
    c=match(y[anchor-R//50-8:anchor+R//50+8],ref)
    peak=int(np.argmax(c))
    result.update(boundary_s=round(anchor/R,6),drift_frames_per_s=[round(float(fit[0]),4) for fit in fits],
        estimated_gap_frames=round(float(shift),4),join_40ms_corr=round(float(c[peak]),6),
        join_adjacent_delta_dbfs=round(float(20*np.log10(max(float(abs(np.diff(captured[len(ref)//2-2:len(ref)//2+3])).max()),1e-10))),2))
    return result

def run(path):
    cap,rate=sf.read(path,always_2d=True)
    y=cap.mean(1)
    if rate!=R:
        g=math.gcd(rate,R)
        y=signal.resample_poly(y,R//g,rate//g)
    rows=json.loads((HERE/'runtime'/'tracks.json').read_text('utf8'))
    results=[scan(row,y) for row in rows]
    data=dict(capture=path.name,capture_rate=rate,duration_s=len(cap)/rate,lag_reference_rate=R,tracks=results)
    (HERE/'game_seams.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf8')
    print(json.dumps([{k:v for k,v in row.items() if k!='probes'} for row in results],ensure_ascii=False,indent=2))
    return data

if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('capture',type=Path,nargs='?',default=HERE.parents[1]/'reports/audio/seams.wav')
    run(cli.parse_args().capture)
