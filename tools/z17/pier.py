"""Seat the rear bevel of Haneoka's brick pier inside its backing wall and foot."""
from repair import *
dst=root/'haneoka'
patches=json.loads((dst/'patches.json').read_bytes())
row=next(r for r in patches if r[0]==0)
path=dst/'0000.stream'
assert hashlib.sha256(path.read_bytes()).hexdigest()==row[3]
with path.open('rb') as f:meshes=[read(f) for _ in range(row[2])]
refs=json.loads(Path('.work/p16/haneoka/manifest.json').read_bytes())['draws']
assert [j for j,g in refs if g[0]==142]==[317]
attrs=meshes[142][0][1]
v=attrs[0].copy()
assert np.allclose(np.unique(v[:,2]),[-1.44,-1.428,-.012,0]) and v[:,1].min()==0
v[v[:,2]<-1.42,2]-=.006
v[v[:,1]<.02,1]+=.03
attrs[0]=v
with path.open('wb') as f:
 for mesh in meshes:write(f,mesh)
row[3]=hashlib.sha256(path.read_bytes()).hexdigest()
(dst/'patches.json').write_text(json.dumps(patches))
