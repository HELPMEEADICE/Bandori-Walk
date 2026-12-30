from joints import *
school='hanasakigawa'
scene=Joints(school)
# Sill is one shared, always resident mesh with 90 rigid placements.
groups=[g for j,g in scene.manifest['draws'] if g[0]==2055]
assert len(groups)==90
src=Path('.work/p16')/school
banks=json.loads((src/'banks.json').read_bytes())
b=max(i for i,t in enumerate(banks) if not t['page'] and t['base']<=2055)
with (src/f'{b:04d}.stream').open('rb') as f:
 for _ in range(2055-banks[b]['base']+1):mesh=read(f)
sill=mesh[1];v=sill[1][0];ix=sill[2][0][1]
assert len(sill[2])==1 and abs(v[:,1].max()+1.06)<1e-5
top=ix[(v[ix,1]==v[:,1].max()).all(axis=1)]
assert len(top)>0
for j in [8607,5302,6530,5931,8160,7690,7205]:
 wall,t=scene.get(j,0,'Wall')
 points=[];ids=[]
 for g in groups:
  assert len(g[4])==1 and g[5]==g[3]==0 and not g[4][0][0]
  xf=np.array(g[4][0][1],dtype='f').reshape(3,4)
  local=v@xf[:,:3].T+xf[:,3]-t
  if abs(local[:,1].max()-.88)>.00001:continue
  height=wall[1][0][:,1]
  z=height[np.argmin(abs(height-.88))]
  assert abs(z-.88)<.00001
  local[:,1]=z
  ids.append(top+len(points)*len(v));points.append(local)
 mask=[0,[np.vstack(points)],[(0,np.vstack(ids))]]
 changes=cut(wall,mask,np.zeros(3,'f'))
 print(j,changes)
 if changes:scene.log.append([j,0,changes])
scene.save()
Path('reports/z17/sills.json').write_text(json.dumps(scene.log))
floor=Joints('haneoka')
for j in [7694,7757,7771]:
 floor.joint((7692,0,'Wall'),(j,0,'AquaFloor'),1,.333)
floor.save()
Path('reports/z17/floor.json').write_text(json.dumps(floor.log))
