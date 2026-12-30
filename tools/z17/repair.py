"""Build a sparse replacement set from immutable 016 streams. Requires Shapely 2.1+."""
from pathlib import Path
import numpy as np,shapely as sh,json,struct,hashlib,io,zlib,collections
from stats import root,load
def read(f):
 def u():return struct.unpack('<I',f.read(4))[0]
 surf=[]
 for _ in range(u()):
  n,k,flags,count=struct.unpack('<4I',f.read(16))
  cols=[3] if flags&4 else [3,3,4,2]+([2] if flags&1 else [])
  v=[np.frombuffer(f.read(n*c*4),'<f4').reshape(n,c) for c in cols]
  def idx(k):return np.frombuffer(f.read(k*4),'<u4').reshape(-1,3)
  levels=[(0,idx(k))]+[(u(),idx(u())) for _ in range(count)]
  surf.append([flags,v,levels])
 return surf
def write(f,mesh):
 f.write(struct.pack('<I',len(mesh)))
 for flags,v,l in mesh:
  f.write(struct.pack('<4I',len(v[0]),l[0][1].size,flags,len(l)-1))
  for x in v:f.write(x.tobytes())
  for j,(d,i) in enumerate(l):
   if j:f.write(struct.pack('<II',d,i.size))
   f.write(i.astype('<u4').tobytes())
def planes(v,idx):
 tri=v[idx].astype(float)
 normal=np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0])
 for k in range(3):
  flat=(np.ptp(tri[:,:,k],axis=1)==0)&(abs(normal[:,k])>2e-6)
  for i in np.flatnonzero(flat):
   yield (k,tri[i,0,k],np.sign(normal[i,k])),i,sh.Polygon(np.delete(tri[i],k,axis=1))
def cut(surface,other=None,translation=None):
 # Subtract earlier triangles using exact local planes. Interpolate every vertex channel.
 flags,v,levels=surface
 if flags&6:return []
 extra=[];result=[];audit=[]
 for level,(dist,idx) in enumerate(levels):
  groups=collections.defaultdict(list)
  if other:
   stable={}
   for l,(_,oi) in enumerate(other[2]):
    masks=collections.defaultdict(list)
    for key,i,poly in planes(other[1][0]+translation,oi):masks[key].append(poly)
    masks={k:sh.union_all(v) for k,v in masks.items()}
    stable={k:p.intersection(masks[k]) for k,p in stable.items() if k in masks} if l else masks
   for key,p in stable.items():
    if p.area>0:groups[key].append((-1,p))
  for key,i,poly in planes(v[0],idx):groups[key].append((i,poly))
  keep=np.ones(len(idx),bool);new=[];area=0.
  for (k,z,sign),items in groups.items():
   if len(items)<2 or (other and items[0][0]!=-1):continue
   tree=sh.STRtree([p for i,p in items])
   for i,p in items:
    if i<0:continue
    clips=[items[j][1] for j in tree.query(p) if items[j][0]<i and (not other or items[j][0]<0)]
    if not clips:continue
    if not any(p.intersection(c).area>1e-7 for c in clips):continue
    q=p.difference(sh.union_all(clips))
    if p.area-q.area<1.e-6:continue
    pieces=sh.constrained_delaunay_triangles(q)
    assert abs(pieces.area-q.area)<1e-6
    keep[i]=False;area+=p.area-q.area
    pts=np.asarray(p.exterior.coords)[:3]
    inv=np.linalg.inv(np.c_[pts,np.ones(3)])
    for part in pieces.geoms:
     if part.area<1.e-10:continue
     xy=np.asarray(part.exterior.coords)[:3]
     weights=np.c_[xy,np.ones(3)]@inv
     if np.linalg.det(weights)<0:weights=weights[::-1]
     assert weights.min()>-1e-5
     start=len(v[0])+3*len(extra)
     extra.append((idx[i],weights))
     new.append([start,start+1,start+2])
  out=np.vstack([idx[keep],np.array(new,dtype='<u4').reshape(-1,3)])
  if not len(out):return []
  if not keep.all():audit.append([level,int((~keep).sum()),len(new),round(area,7)])
  result.append((dist,out))
 if audit:
  if extra:
   for j,x in enumerate(v):v[j]=np.vstack([x]+[w@x[t] for t,w in extra]).astype('<f4')
  surface[2]=result
 return audit
def build(s):
 src=Path('.work/p16')/s
 folder=Path('assets/schools')/s
 banks=json.loads((src/'banks.json').read_bytes())
 manifest=json.loads((src/'manifest.json').read_bytes())
 assert manifest['source']==hashlib.sha256((folder/'campus.bw').read_bytes()).hexdigest()
 table,m,h=load(s)
 # Palette solids only. Exclude wind, live handles, and independently ranged surfaces.
 sel=h[(h['cos']>0)&(h['gap']<1e-6)&(h['area']>.001)&(h['a']==h['b'])&(h['s']==h['t'])]
 targets=collections.defaultdict(set)
 for obj,slot in np.unique(np.stack([sel['a'],sel['s']],axis=1),axis=0):
  path,_,_,mats,*_=table[obj]
  if m[mats[slot]][0]=='__palette__':targets[int(path.split('Batch')[-1])].add(int(slot))
 refs={};jobs=collections.defaultdict(dict)
 for j,g in manifest['draws']:
  if j<0:continue
  b=max(i for i,r in enumerate(banks) if not r['page'] and r['base']<=g[0])
  refs[j]=(b,g[0]-banks[b]['base'],g)
 for p in manifest['pages']:
  b=next(i for i,r in enumerate(banks) if r['path']==p['path'])
  for j,g in p['rows']:refs[j]=(b,g[0],g)
 def bank(b):
  buf=(src/f'{b:04d}.stream').read_bytes()
  assert hashlib.sha256(buf).hexdigest()==banks[b]['hash']
  f=io.BytesIO(buf)
  return [read(f) for _ in range(banks[b]['count'])]
 for j,slots in targets.items():
  b,i,g=refs[j]
  if g[2]==0 and not any(row[0] for row in g[4]):jobs[b][i]=(j,slots)
 if s=='tsukinomori':
  b,i,g=refs[8908];tile=bank(b)[i][0]
  assert m[g[1][0]][0]=='Mosaic'
  offset=np.array(g[4][0][1],dtype='f').reshape(3,4)[:,3]
  b,i,g=refs[9];assert m[g[1][0]][0]=='Soil'
  jobs[b][i]=(9,{0})
 if s=='haneoka':
  b,i,g=refs[317];assert [m[x][0] for x in g[1][:2]]==['Sunbrick','Concrete']
  jobs[b][i]=(317,{1})
 dst=root/s;dst.mkdir(exist_ok=True)
 patches=[];log=[]
 for b,ids in jobs.items():
  meshes=bank(b);before=len(log)
  for i,(j,slots) in ids.items():
   for slot in sorted(slots):
    surf=meshes[i][slot]
    if s=='tsukinomori' and j==9:changes=cut(surf,tile,offset)
    elif s=='haneoka' and j==317:changes=cut(surf,meshes[i][0],np.zeros(3,'f'))
    else:changes=cut(surf)
    if changes:log.append([j,slot,changes])
  if len(log)==before:continue
  f=io.BytesIO()
  for mesh in meshes:write(f,mesh)
  path=dst/f'{b:04d}.stream';path.write_bytes(f.getvalue())
  patches.append([b,banks[b]['base'],len(meshes),hashlib.sha256(f.getvalue()).hexdigest()])
 (dst/'patches.json').write_text(json.dumps(patches))
 Path('reports/z17',s+'_cuts.json').write_text(json.dumps(log))
 print(s,len(patches),len(log),[r for r in log if r[0] in (9,317,1898,2272)],flush=True)
if __name__=='__main__':
 for s in ['tsukinomori','haneoka','hanasakigawa']:build(s)
