"""Build a compact inverted file index over normalized, weighted pose vectors."""
from pathlib import Path
import json
import numpy as np
from scipy.cluster.vq import kmeans2
p=Path('assets/motion')
catalog=json.loads((p/'catalog.json').read_text(encoding='utf-8'))
d=np.fromfile(p/'db.mm','<f4').reshape(-1,160)
assert len(d)==catalog['frames'] and np.isfinite(d).all()
# Group XYZ triples so the GDScript search uses native Vector3 operations.
# Mean cancels in the pairwise differences. Cap inverse scales on straight trajectories.
std=np.maximum(catalog['std'],[.09,.09,.16,.16]*4+[.24,.24,.6,.43,.43]+[.045,.045,.045,.38,.38,.38]*8)
weight=np.array(catalog['weights'],float)
assert len(weight)==69 and min(weight)>=0
for s,e,budget in [(0,16,5.0),(16,19,1.4),(19,21,.8),(21,69,1.9)]:
    weight[s:e]*=budget/max(1e-8,weight[s:e].sum())
scale=(np.sqrt(weight)/std).astype('<f4')
q=d[:,:69]*scale
# Keep terminal samples for playback, but do not enter the final fifth of a second.
ids=np.flatnonzero(d[:,158]>=6)
n=min(192,max(32,len(ids)//45))
centers,label=kmeans2(q[ids],n,iter=13,minit='++',seed=158)
with (p/'search.mm').open('wb') as f:
    np.array([n,len(d)],'<i4').tofile(f)
    scale.tofile(f)
    centers.astype('<f4').tofile(f)
    for k in range(n):
        members=ids[label==k]
        np.array([len(members),*members],'<i4').tofile(f)
    q.astype('<f4').tofile(f)
print(len(ids),n,np.percentile(np.bincount(label),[0,50,95,100]))
