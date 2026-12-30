"""Evaluated lossless exchange for spatial re-batching. One geometry per Blender datablock.
Runtime uses real meshes for text, original normals, tangents and material assignment.
"""
import os,sys,json,time,math
from pathlib import Path
import bpy,numpy as np
from collections import Counter
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sources import P,dump,sha,blend
sys.path.insert(0,str(Path(__file__).resolve().parent))
k=sys.argv[sys.argv.index('--')+1]
D=P/'reports/raw'/k
def load(name):return json.loads((D/name).read_text(encoding='utf-8'))
def get(coll,key,n,dtype=np.float32):
    v=np.empty((len(coll),n),dtype=dtype)
    coll.foreach_get(key,v.ravel())
    return v
def to_godot(a):
    r=a[:,[0,2,1]]
    r[:,2]*=-1
    return r
def serial(a):
    if isinstance(a,(str,float,int,bool)):return a
    if hasattr(a,'to_dict'):return a.to_dict()
    return [serial(i) for i in a]
def make_mesh(o):
    ev=o.evaluated_get(dg)
    clear=o.type!='MESH' or len(o.modifiers)
    m=ev.to_mesh(preserve_all_data_layers=True,depsgraph=dg) if clear else ev.data
    n=len(m.loops)
    if n==0:
        if clear:ev.to_mesh_clear()
        empty.append(o.name)
        return None
    m.calc_loop_triangles()
    verts=get(m.vertices,'co',3)
    li=get(m.loops,'vertex_index',1,np.int32)[:,0]
    tris=get(m.loop_triangles,'loops',3,np.int32)
    # Godot clockwise front faces. The transform C has determinant +1.
    tris=tris[:,[0,2,1]].copy()
    slots=get(m.loop_triangles,'material_index',1,np.int32)
    buf=np.zeros((n,12),np.float32)
    buf[:,0:3]=to_godot(verts[li])
    buf[:,3:6]=to_godot(get(m.corner_normals,'vector',3))
    valid=m.uv_layers.active
    if valid:
        buf[:,10:12]=get(valid.data,'uv',2)
        buf[:,11]=1.-buf[:,11]
    # Generate tangent vectors from the original UV seams. Text has none.
    need_fallback=True
    if valid and np.max(get(m.polygons,'loop_total',1,np.int32),initial=0)<=4:
        try:
            m.calc_tangents(uvmap=valid.name)
            buf[:,6:9]=to_godot(get(m.loops,'tangent',3))
            buf[:,9]=-get(m.loops,'bitangent_sign',1)[:,0]
            m.free_tangents()
            need_fallback=False
        except RuntimeError:pass
    if need_fallback:
        if valid:
            fallbacks.append(o.name)
            a,b,c=(buf[q] for q in tris.T)
            ab=b-a;ac=c-a
            T=ab[:,:3]*ac[:,11:12]-ac[:,:3]*ab[:,11:12]
            det=ab[:,10]*ac[:,11]-ac[:,10]*ab[:,11]
            T*=np.sign(det.reshape(-1,1))
            T-=np.sum(T*a[:,3:6],axis=1,keepdims=True)*a[:,3:6]
            T/=np.maximum(np.linalg.norm(T,axis=1,keepdims=True),1.e-12)
            for q in tris.T:
                buf[q,6:9]=T
                buf[q,9]=-np.sign(det)
    weak=(np.sum(buf[:,6:9]**2,axis=1)<.8)|(np.abs(buf[:,9])<.5)
    if np.any(weak):
        N=buf[weak,3:6]
        basis=np.zeros_like(N);basis[:,0]=1;sel=np.abs(N[:,0])>.7;basis[sel,0]=0;basis[sel,1]=1
        T=np.cross(N,basis)
        buf[weak,6:9]=T/np.maximum(np.linalg.norm(T,axis=1,keepdims=True),1.e-8)
        buf[weak,9]=1.
    assert np.all(np.isfinite(buf)),o.name
    bad_normals=int(np.sum(np.sum(buf[:,3:6]**2,axis=1)<.75))
    a,b,c=(buf[i,:3] for i in tris.T)
    degenerate=int(np.sum(np.sum(np.cross(b-a,c-a)**2,axis=1)<1.e-22))
    tri=np.column_stack((tris,slots)).astype('<i4',copy=False)
    pos=stream.tell();stream.write(buf);stream.write(tri)
    info=dict(offset=pos,v=n,t=len(tris),aabb=[buf[:,:3].min(axis=0).tolist(),buf[:,:3].max(axis=0).tolist()],used=list(map(int,np.unique(slots))),bad_normals=bad_normals,degenerate=degenerate,uv=bool(valid))
    if clear:ev.to_mesh_clear()
    return info
sc=bpy.context.scene
bpy.context.view_layer.update()
dg=bpy.context.evaluated_depsgraph_get()
F=P/'.work'/k
F.mkdir(parents=True,exist_ok=True)
src=load('master.json')
assert src['sha256']==sha(Path(bpy.data.filepath))
rows=load('objects.json')
assert not src['mods'] and not src['shape_keys'] and not src['instances_collection'] and not src['mirrors'] and all(int(x)<=1 for x in src['uv_layers']) and list(src['colors'])==['[]'], 'source layout changed; require explicit new evaluation rules'
attr='HNK_Lamp HNK_LampOwner HNK_open HNK_power moving_host dark_oak lesson outer_pane timber_lift velvet_lift west_music west_plaster motion_carrier opening_part opening_id opening_kind time_hand source_watt aspect_ratio native_size width height states focus_point target_variant gate_variant view_variant area'.split()
empty=[];fallbacks=[];table={};counter=Counter();tri_count=0;start=time.monotonic()
with open(F/'geometry.tmp','wb') as stream:
    for r in rows:
        o=sc.objects[r['name']]
        for a in attr:
            if a in o:r[a]=serial(o[a])
        if r['type'] not in ('MESH','FONT','CURVE','SURFACE'):continue
        gid=r['type']+':'+r['data']
        if gid not in table:table[gid]=make_mesh(o)
        rec=table[gid]
        if not rec: continue
        if not r['materials']:
            r['materials']=[m.name for m in o.data.materials if m]
        if max(rec['used'])>=len(r['materials']) or not all(r['materials'][q] for q in rec['used']):
            print('MISSING MATERIAL',r['name'],r['materials'],rec['used'],flush=True)
        r['gid']=gid
        tri_count+=rec['t']
        counter[r['category']]+=rec['t']
        if len(table)%1000==0 and r['type']=='MESH':print('MESH',len(table),tri_count,int(time.monotonic()-start),flush=True)
(F/'geometry.tmp').replace(F/'geometry.bin')
if k=='haneoka':
    import lift_extract
    dump(D/'lifts.json',lift_extract.extract(sc))
info=dict(method='Evaluated vertex corner normal, Surface UV + MikkTSpace, clockwise, (x,z,-y), fonts to mesh',sha256=src['sha256'],geometry_count=len(table),unique_triangles=sum(r['t'] for r in table.values() if r),placed_triangles=tri_count,unique_loops=sum(r['v'] for r in table.values() if r),empty=empty,tangent_fallback=fallbacks,categories=counter,bad_normals=sum(r['bad_normals'] for r in table.values() if r),degenerate=sum(r['degenerate'] for r in table.values() if r),size=(F/'geometry.bin').stat().st_size)
dump(D/'geometry.json',table,None)
dump(D/'members.json',rows,None)
dump(P/'reports/upstream'/(k+'_geometry.json'),info)
print('DONE',str(info)[:1200],round(time.monotonic()-start,2),flush=True)
