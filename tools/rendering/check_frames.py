"""Audit actual 60 Hz pan pairs and the preset timing records, without interpolation."""
import json, statistics
from pathlib import Path
import numpy as np
from PIL import Image

root=Path(__file__).resolve().parents[2]/'reports/render014'
def read(file):
    return json.loads((root/file).read_text(encoding='utf8'))
def rgb(file):
    pixels=np.asarray(Image.open(root/file).convert('RGB'))
    assert pixels.shape==(720,1280,3) and pixels.std()>1, file
    return pixels.astype(np.float32)
def measure(school):
    curves=[]
    previous=None
    for i in range(42):
        raw,blur=(rgb(f'sequence/{school}/{mode}_{i:02d}.png') for mode in ['clear','blur'])
        difference=np.abs(blur-raw)
        curves.append(dict(frame=i,mean_delta=float(difference.mean()),p99=float(np.percentile(difference,99)),
                            changed_over_3=float((difference.max(-1)>3).mean()),consecutive_mae=None if previous is None else float(np.abs(blur-previous).mean())))
        previous=blur
    values=[row['mean_delta'] for row in curves]
    return dict(moving_mae=statistics.mean(values[4:29]),stopped_mae=statistics.mean(values[36:]),frames=curves)

data=read('bench.json')
assert len(data['performance'])==15 and not data['errors']
for r in data['performance']:
    for key in ['gpu','frame']:
        values=sorted(r[key+'_samples'])
        assert len(values)==90 and values[0]>0
        assert r[key+'_ms']==values[45] and r[key+'_p95']==values[85]
assert not read('photo/measurements.json')['failures']
assert not read('layers/logical.json')['errors']
assert not read('weather.json')['errors']
schools=read('comparison.json')['schools']
assert len(read('weather.json')['shots'])==42
out={'pairs':{}, 'method':'Per-channel RGB8 mean absolute error, captures with vs without motion blur. Includes differences in independent temporal sequences. Frames 0–29 turn, 30–41 stopped. Input is 60 Hz.'}
for school in schools:
    out['pairs'][school]=r=measure(school)
    print(school,r['moving_mae'],r['stopped_mae'])
    assert r['moving_mae']>r['stopped_mae']
out['scope']={'frames':252,'gpu_samples':1350,'presets':5,'weather_views':42}
(root/'motion.json').write_text(json.dumps(out,indent=2),encoding='utf8')
