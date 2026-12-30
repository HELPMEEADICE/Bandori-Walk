"""Independently compare joins to the first occurrence using FFmpeg and stdlib WAV."""
import hashlib, json, subprocess, wave
from pathlib import Path
import numpy as np
from scipy.signal import resample_poly

DIR=Path(__file__).resolve().parent
OUT=DIR/'runtime'
def rms(x):
    return float(np.sqrt(np.mean(x*x)))
def db(x):
    return round(20*np.log10(max(x,1e-12)),4)
def check(row):
    dst=OUT/row['file']
    data=json.loads((DIR/(dst.stem+'.json')).read_text('utf8'))
    src=DIR.parents[1]/'music'/(row['title']+'.mp3')
    assert hashlib.sha256(src.read_bytes()).hexdigest()==data['source_sha256']
    assert hashlib.sha256(dst.read_bytes()).hexdigest()==data['wav_sha256']
    raw=subprocess.check_output(['ffmpeg','-loglevel','error','-i',str(src),'-map','0:a:0','-f','f32le','-'])
    x=np.frombuffer(raw,'<f4').reshape(-1,2).astype(float)
    with wave.open(str(dst),'rb') as w:
        assert (w.getframerate(),w.getnchannels(),w.getsampwidth())==(44100,2,2)
        y=np.frombuffer(w.readframes(w.getnframes()),'<i2').reshape(-1,2).astype(float)/32768
    a=row['loop_start']
    b=row['loop_end']
    assert 0<a<b==len(y) and len(x)==data['source_frames']
    # Wrap the outgoing and incoming blocks, inspect native samples.
    p=(b-a)
    j=np.arange(-22050,22050)
    buf=y[a+(j%p)]
    n=22050
    ref=x[data['edit']['trim_frames']+a+j]
    edge=slice(n-1,n+1)
    jump=float(abs(np.diff(buf[edge],axis=0)).max())
    err=float(abs(np.diff(buf[edge]-ref[edge],axis=0)).max())
    neighborhood=buf[n-4410:n+4410]
    origin=ref[n-4410:n+4410]
    deriv=abs(np.diff(neighborhood,axis=0)).max(axis=1)
    resampled=resample_poly(neighborhood,4,1,axis=0)
    r=float(np.corrcoef(neighborhood.ravel(),origin.ravel())[0,1])
    rel=db(rms(neighborhood-origin)/rms(origin))
    delta=db(rms(neighborhood)/rms(origin))
    assert r>.997 and err<3/32768 and abs(delta)<.2 and jump<np.percentile(deriv,99)
    return dict(title=row['title'],cycle_frames=p,cycle_seconds=p/44100,
        boundary_derivative_error_lsb=round(err*32768,3),
        boundary_delta_dbfs=db(jump),boundary_delta_percentile=round(float(np.mean(deriv<=jump))*100,3),
        center_200ms_corr=round(r,8),center_200ms_relative_difference_db=rel,
        center_200ms_rms_difference_db=delta,center_200ms_4x_peak_dbfs=db(np.max(abs(resampled))))
if __name__=='__main__':
    results=[check(row) for row in json.loads((OUT/'tracks.json').read_text('utf8'))]
    print(json.dumps(results,ensure_ascii=False,indent=2))
    (DIR/'seams.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf8')
