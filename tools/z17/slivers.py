"""Use the quantized runtime positions to catch triangles collapsed by packing."""
from repair import *
def fix(s):
 dst=root/s;src=Path('.work/p16')/s
 banks=json.loads((src/'banks.json').read_bytes())
 manifest=json.loads((src/'manifest.json').read_bytes())
 issues=json.loads(Path('reports/z17/blender_first.json').read_bytes())[s]['tiny']
 patches=json.loads((dst/'patches.json').read_bytes())
 for row in patches:
  b,base,count,h=row
  rows=manifest['draws'] if not banks[b]['page'] else next(p['rows'] for p in manifest['pages'] if p['path']==banks[b]['path'])
  todo=[(g[0]-base,slot) for j,g in rows for name,slot,_ in issues if name==f'Batch{j}' and 0<=g[0]-base<count and j>=0]
  if not todo:continue
  path=dst/f'{b:04d}.stream'
  assert hashlib.sha256(path.read_bytes()).hexdigest()==h
  with path.open('rb') as f:meshes=[read(f) for _ in range(count)]
  for i,slot in todo:
   surf=meshes[i][slot]
   print(s,b,i,slot,surf[0],end=' ')
   surf[0]&=~8
   pos=surf[1][0]
   for l,(d,ix) in enumerate(surf[2]):
    t=pos[ix]
    area=np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1)*.5
    print(int(sum(area<1e-10)),end=' ')
    surf[2][l]=(d,ix[area>=1e-10])
   print()
  with path.open('wb') as f:
   for mesh in meshes:write(f,mesh)
  row[3]=hashlib.sha256(path.read_bytes()).hexdigest()
 (dst/'patches.json').write_text(json.dumps(patches))
for s in ['hanasakigawa','haneoka']:fix(s)
