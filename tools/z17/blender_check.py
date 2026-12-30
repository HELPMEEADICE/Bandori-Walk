"""Blender --background --factory-startup --python tools/z17/blender_check.py"""
import os,bpy,numpy as np,json,struct
from pathlib import Path
from mathutils.bvhtree import BVHTree
root=Path('.work/z17')/os.getenv('ZTAG','rescan')
out={}
for f in root.glob('*.bin'):
 rows,mats=json.loads(f.with_suffix('.json').read_bytes())
 slots={(f'Batch{j}',slot) for j,slot,_ in json.loads(Path('reports/z17',f.stem+'_cuts.json').read_bytes())}
 if f.stem=="haneoka":slots.add(("Batch317",0));slots.update((f"Batch{j}",slot) for j,slot,_ in json.loads(Path("reports/z17/interfaces.json").read_bytes()))
 if f.stem!="tsukinomori":
  extra='floor' if f.stem=='haneoka' else 'sills'
  slots.update((f'Batch{j}',slot) for j,slot,_ in json.loads(Path('reports/z17',extra+'.json').read_bytes()))
 slots.update((f'Batch{dst[0]}',dst[1]) for dst,*_ in json.loads(Path('reports/z17/facade.json').read_bytes())[f.stem])
 if f.stem=='tsukinomori':slots.update((f'Batch{j}',slot) for j,slot,_ in json.loads(Path('reports/z17/panels.json').read_bytes()))
 seen=set();offsets=[];count=0;modified=[];tiny=[];faces=0
 with f.open('rb') as buf:
  u=lambda:struct.unpack('<I',buf.read(4))[0]
  while (op:=u()):
   if op==1:
    data=[]
    for _ in range(u()):
     n=u();start=buf.tell();buf.seek(n*12,1);k=u();buf.seek(4*k,1)
     data.append((start,n,k))
    offsets.append(data)
   else:
    mid=u();buf.seek(48,1);name=rows[count][0].split('/')[-1];count+=1
    mark=buf.tell()
    for slot,(start,n,k) in enumerate(offsets[mid]):
     if (name,slot) not in slots or (mid,slot) in seen:continue
     seen.add((mid,slot));buf.seek(start)
     v=np.frombuffer(buf.read(12*n),'<f4').reshape(-1,3)
     buf.seek(4,1)
     idx=np.frombuffer(buf.read(k*4),'<u4').reshape(-1,3)
     assert np.isfinite(v).all() and idx.max()<n
     mesh=bpy.data.meshes.new(name)
     mesh.from_pydata(v.tolist(),[],idx.tolist())
     if mesh.validate():modified.append([name,slot])
     area=np.empty(len(mesh.polygons),dtype='f')
     mesh.polygons.foreach_get('area',area)
     if (area<1e-10).any():tiny.append([name,slot,int((area<1e-10).sum())])
     faces+=len(area)
     tree=BVHTree.FromPolygons(v.tolist(),idx.tolist(),all_triangles=True)
     assert tree.find_nearest(v[idx[0,0]])[0] is not None
     bpy.data.meshes.remove(mesh)
    buf.seek(mark)
 out[f.stem]=dict(expected=len(slots),checked=len(seen),faces=faces,validate_changes=modified,tiny=tiny)
 print(f.stem,len(slots),len(seen),faces,len(modified),sum(r[2] for r in tiny))
Path('reports/z17/blender.json').write_text(json.dumps(out,indent=1))
