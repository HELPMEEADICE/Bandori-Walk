"""Independent checks of captured telemetry, decoded game audio, assets and languages."""
from pathlib import Path
import json, re, subprocess
import numpy as np

ROOT=Path(__file__).resolve().parents[2]
D=ROOT/'reports/weather'
read=lambda name: json.loads((D/(name+'.json')).read_text(encoding='utf8'))
rows=read('cycles')
meta=read('media')
bench=read('bench')
matrix=read('matrix')
assert len(matrix)==45 and len(bench['performance'])==12 and not bench['errors']
assert not read('logic')['failures']
assert not read('ui_actual')['failures']
res={}
keys=None
langs={}
for path in (ROOT/'localization').glob('*.po'):
    pairs=re.findall('^msgid "(.+)"\nmsgstr "(.+)"',path.read_text(encoding='utf8'),re.M)
    words=dict(pairs)
    assert len(words)==len(pairs)
    if keys is None:keys=set(words)
    assert keys==set(words)
    assert len(set(words['WEATHER_'+str(i)] for i in range(13)))==13
    langs[path.stem]=len(words)
assert len(langs)==4
for school,info in meta.items():
    data=[x for x in rows if x['id']==school]
    pcm=subprocess.check_output(['ffmpeg','-v','error','-i',D/(school+'.mp4'),'-vn','-ac','1','-ar','12000','-f','f32le','-'])
    signal=np.frombuffer(pcm,'<f')
    assert len(signal)>=info['seconds']*12000-100
    level=float(10*np.log10(np.mean(signal**2)))
    assert -80 < level < -4
    s=res[school]={'rms_dbfs':level,'samples':len(data),'peak_rain':max(x['rain'] for x in data),'end_film':data[-1]['film'],'end_pool':data[-1]['pool']}
    assert s['peak_rain']>.9 and s['end_pool']>.42 and data[-1]['rain']<.02
    assert any(x['covered'] and x['zone']=='class' and x['rain']>.8 for x in data)
    assert any(x['glass']>.2 and x['rain']<.06 for x in data)
    if school=='window':
        assert all(x['covered'] for x in data)
        continue
    assert sum(1 for item in matrix if item[0]==school and item[1].endswith(('_0','_2','_10')))==12
    day=[x for x in data if x['frame']<576]
    s['solar_range']=[min(x['sun'] for x in day),max(x['sun'] for x in day)]
    assert s['solar_range'][0]<-25 and s['solar_range'][1]>68
    assert day[-1]['date']==day[0]['date']+1 and abs(day[-1]['time']-4)<.05
    flash=next(x for x in data if x['flash']>.1)
    thunder=next(x for x in data if x['thunder']>data[0]['thunder'])
    delay=(thunder['frame']-flash['frame'])/24
    expected=flash['distance']/(331.3+.606*22)
    assert abs(delay-expected)<.26
    s.update(flash_frame=flash['frame'],first_thunder_sample=thunder['frame'],distance_m=flash['distance'],lag_s=delay,expected_s=expected)
    # 34-150 Hz energy before and after the expected arrival.
    idx=round((flash['frame']/24+expected)*12000)
    def bass(block):
        spec=np.fft.rfft(block*np.hanning(len(block)))
        bins=np.fft.rfftfreq(len(block),1/12000)
        return (abs(spec[(bins>=34)&(bins<=150)])**2).sum()
    s['bass_delta_db']=float(10*np.log10(bass(signal[idx:idx+9600])/bass(signal[idx-9600:idx])))
result={'takes':res,'translations':langs,'covered_probes':sum(r[3] for r in bench['shelter']),'matrix':len(matrix)}
(D/'audit.json').write_text(json.dumps(result,indent=2),encoding='utf8')
print(json.dumps(result,indent=2))
