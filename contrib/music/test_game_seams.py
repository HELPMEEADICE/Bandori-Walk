import json, numpy as np, soundfile as sf
from scipy import signal
import game_seams as g
rows=json.loads((g.HERE/'runtime'/'tracks.json').read_text('utf8'))
parts=[]
for i,row in enumerate(rows):
    x,r=sf.read(g.HERE/'runtime'/row['file'])
    a,b=row['loop_start'],row['loop_end']
    parts.append(np.r_[x[b-2*r:b],np.zeros((i*100,2)),x[a:a+2*r]])
y=signal.resample_poly(np.vstack(parts),160,147,axis=0)
y=signal.resample_poly(y.mean(1),147,160)
for i,row in enumerate(rows):
    d=g.scan(row,y)
    print(row['title'],d['estimated_gap_frames'],d['join_40ms_corr'])
    assert abs(d['estimated_gap_frames']-i*100)<.01
