from repair import *
class Joints:
 def __init__(self,s):
  src=Path('.work/p16')/s
  dst=root/s
  banks=json.loads((src/'banks.json').read_bytes())
  manifest=json.loads((src/'manifest.json').read_bytes())
  materials=json.loads((root/(s+'.json')).read_bytes())[1]
  patches={p[0]:p for p in json.loads((dst/'patches.json').read_bytes())}
  data={};log=[]
  def page_mesh(path,mid):
   b=next(i for i,t in enumerate(banks) if t['page'] and t['path']==path)
   if b not in data:
    with ((dst if b in patches else src)/f'{b:04d}.stream').open('rb') as f:
     data[b]=[read(f) for _ in range(banks[b]['count'])]
   return data[b][mid]
  self.page_mesh=page_mesh
  def surface(j,slot,mat,mask=False):
   g=next(g for key,g in manifest['draws'] if key==j)
   assert g[3]==g[5]==0 and (mask or len(g[4])==1) and all(not row[0] for row in g[4])
   assert materials[g[1][slot]][0]==mat
   assert sum(h[0]==g[0] for i,h in manifest['draws'])==1
   b=max(i for i,t in enumerate(banks) if not t['page'] and t['base']<=g[0])
   if b not in data:
    with ((dst if b in patches else src)/f'{b:04d}.stream').open('rb') as f:
     data[b]=[read(f) for _ in range(banks[b]['count'])]
   surf=data[b][g[0]-banks[b]['base']][slot]
   return surf
  def get(j,slot,mat):
   surf=surface(j,slot,mat)
   g=next(g for key,g in manifest["draws"] if key==j)
   assert len(surf[2])==1
   t=np.array(g[4][0][1],dtype='f').reshape(3,4)
   assert np.array_equal(t[:,:3],np.eye(3))
   return surf,t[:,3]
  def joint(a,b,axis,z):
   obj,offset=get(*a);other,t=get(*b)
   # Limit the mask to one inspected plane. Both materials use two-sided lighting.
   pts=other[1][0];ix=other[2][0][1]
   keep=np.max(abs(pts[ix,axis]+t[axis]-z),axis=1)<.00001
   assert keep.any()
   ix=ix[keep]
   mask=[0,[pts],[(0,np.vstack([ix,ix[:,::-1]]))]]
   changes=cut(obj,mask,t-offset)
   print(a,b,changes)
   if changes:log.append([*a[:2],changes])
  def save():
   for b,meshes in data.items():
    f=io.BytesIO()
    for mesh in meshes:write(f,mesh)
    path=dst/f'{b:04d}.stream'
    path.write_bytes(f.getvalue())
    patches[b]=[b,banks[b]['base'],len(meshes),hashlib.sha256(f.getvalue()).hexdigest()]
   (dst/'patches.json').write_text(json.dumps(list(patches.values())))
  self.surface=surface;self.save=save;self.get=get;self.joint=joint;self.log=log;self.manifest=manifest;self.data=data
