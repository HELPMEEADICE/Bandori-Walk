"""Bake foot-height fields into convex rectangular cells and shared portals."""
import numpy as np
from collections import defaultdict
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
D=.16
def bake(a,levels,bounds):
 x0,z0,x1,z1=bounds
 X=np.arange(x0,x1,D); Z=np.arange(z0,z1,D)
 H=np.full((2*len(levels),len(Z),len(X)),-100.,np.float32)
 cuts=np.sort(np.r_[np.array(levels)+1.48,np.array(levels[:-1])+2.78])
 solids=[]
 for mat,size,t,r,layer,n in a['static']:
  m=np.reshape(mat,(3,4)); x,y,z=m[:,3]; w,h,d=np.array(size)/2
  dx,dy,dz=abs(m[:,:3])@[w,h,d]
  if x+dx<x0 or z+dz<z0 or x-dx>x1 or z-dz>z1:continue
  if t not in ('floor','platform','tread','landing','roof','ramp','step','stair','street','terrain','pavement'):
   solids.append((m,w,h,d,dx,dy,dz));continue
  if m[1,1]<.55:continue
  i,j=X.searchsorted([x-dx-.01,x+dx+.01]);u,v=Z.searchsorted([z-dz-.01,z+dz+.01])
  xx=X[None,i:j]-x;zz=Z[u:v,None]-z
  yy=(h-m[0,1]*xx-m[2,1]*zz)/m[1,1]
  mask=(abs(m[0,0]*xx+m[1,0]*yy+m[2,0]*zz)<=w+.012)&(abs(m[0,2]*xx+m[1,2]*yy+m[2,2]*zz)<=d+.012)
  Y=y+yy
  f=np.searchsorted(cuts,Y)
  for l in range(np.searchsorted(cuts,y-dy),np.searchsorted(cuts,y+dy)+1):
   cell=H[l,u:v,i:j];np.maximum(cell,Y,out=cell,where=mask&(f==l))
 valid=(H>-1.7)&(H<levels[-1]+1.7)
 valid[:-1]&=(H[1:]< -50)|(H[1:]-H[:-1]>1.76)
 # Allow passages only where the fully opened leaf leaves clearance.
 from scipy.spatial.transform import Rotation
 for g in a['moving'].values():
  if g['kind'] not in ('door','cabinet','drawer','cubicle'):continue
  for part in g['parts']:
   spec=part['spec']
   if spec['mode'] not in ('swing','slide'):continue
   base=np.vstack([np.reshape(part['base'],(3,4)),[0,0,0,1]])
   delta=np.array(spec['axis'])*spec['open' if g['kind']=='door' else 'closed']
   if spec['mode']=='slide':base[:3,3]+=base[:3,:3]@delta
   else:base[:3,:3]=base[:3,:3]@Rotation.from_rotvec(np.deg2rad(delta)).as_matrix()
   for loc,size,*_ in part['boxes']:
    m=(base@np.vstack([np.reshape(loc,(3,4)),[0,0,0,1]]))[:3]
    half=np.array(size)/2
    solids.append((m,*half,*(abs(m[:,:3])@half)))
 for m,w,h,d,dx,dy,dz in solids:
  x,y,z=m[:,3];R=.32
  i,j=X.searchsorted([x-dx-R,x+dx+R]);u,v=Z.searchsorted([z-dz-R,z+dz+R])
  xx=X[None,i:j]-x;zz=Z[u:v,None]-z
  if abs(m[1,1])>.999:
   mask=np.maximum(abs(m[0,0]*xx+m[2,0]*zz)-w,0)**2+np.maximum(abs(m[0,2]*xx+m[2,2]*zz)-d,0)**2<R**2
  else:mask=True
  sub=H[:,u:v,i:j]
  valid[:,u:v,i:j]&=~(mask&(sub+.19<y+dy)&(sub+1.66>y-dy))
 # Split at height changes and every 4.8m to limit portal detours.
 ids=np.full(H.shape,-1,np.int32);cells=[]
 for l in range(len(H)):
  prev={}
  for j,row in enumerate(valid[l]):
   if j%30==0:prev={}
   h=H[l,j].round(2)
   cuts_=np.flatnonzero(np.r_[True,(h[1:]!=h[:-1])|(row[1:]!=row[:-1])|(np.arange(1,len(row))%30==0),True])
   now={}
   for i,e in zip(cuts_[:-1],cuts_[1:]):
    if not row[i]:continue
    key=(i,e,h[i]);idx=prev.get(key,len(cells))
    if idx==len(cells):cells.append([X[i],Z[j],X[e-1],Z[j],h[i]])
    else:cells[idx][3]=Z[j]
    ids[l,j,i:e]=idx;now[key]=idx
   prev=now
 cells=np.array(cells,dtype=float).round(3)
 edges={}
 for axis in [1,2]:
  for dl in [0,-1,1,-2,2]:
   other=np.roll(np.roll(ids,-1,axis),dl,0)
   sel=(ids>=0)&(other>=0)&(ids!=other)
   if axis==1:sel[:,-1,:]=False
   else:sel[:,:,-1]=False
   pairs=np.unique(np.stack([ids[sel],other[sel]],1),axis=0)
   for p,q in pairs:
    A,B=cells[p],cells[q]
    if abs(A[4]-B[4])>.205:continue
    edges[int(p),int(q)]=[(max(A[i],B[i])+min(A[i+2],B[i+2]))*.5 for i in (0,1)]
 graph=coo_matrix((np.ones(len(edges)),tuple(zip(*edges))),shape=(len(cells),)*2)
 _,groups=connected_components(graph,directed=False)
 def locate(pt):
  x,y,z=pt
  return np.argmin(np.maximum(np.maximum(cells[:,0]-x,x-cells[:,2]),0)**2+np.maximum(np.maximum(cells[:,1]-z,z-cells[:,3]),0)**2+(y-cells[:,4])**2)
 gate=groups[locate(a['spawn'])]
 print(a['school'],len(cells),len(edges),'gate',sum(groups==gate),'missing',[p['id'] for p in a['places'] if groups[locate(p['point'])]!=gate],flush=True)
 return dict(c=cells.tolist(),e=[[p,q,round(x,3),round(z,3)] for (p,q),(x,z) in edges.items()])
