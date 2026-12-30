"""Read the actual saved scene in a factory Blender session. No save or upstream code execution."""
import bpy,sys,math,json,time,hashlib
from collections import Counter,defaultdict
from mathutils import Vector
from pathlib import Path
from itertools import chain
from math import radians
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sources import dump,sha,P,SCHOOLS,blend
k=sys.argv[sys.argv.index('--')+1]
scene=bpy.context.scene
bpy.context.view_layer.update()
dg=bpy.context.evaluated_depsgraph_get()
objects=list(scene.objects)
def tidy(a):return [round(float(x),7) for x in a]
def serial(v):
    if v is None or isinstance(v,(int,float,str,bool)):return v
    if hasattr(v,"to_dict"):return v.to_dict()
    return [serial(x) for x in v]
def matrix(m):return [tidy(r) for r in m][:3]
def onscreen(o):
    return not o.hide_render and o.get('category','')!='Collision' and o.visible_get()
def setup(o):
    keys='building_id floor_id room_id variant category evidence_level reference_ids lod_level prototype attached_to motion_value rest_world motion_base framed_pane cool_class_ceiling HNK_OuterNormal HNK_FacadeExposure HNK_Portico'.split()
    md={key:serial(o.get(key)) for key in keys if key in o}
    ev=o.evaluated_get(dg)
    m=ev.matrix_world.copy()
    r=dict(id=o.get('asset_id',o.name),name=o.name,type=o.type,data=o.data.name if o.data else '',matrix=matrix(m),parent=o.parent.name if o.parent else '',**md)
    if o.get('interaction'):r['action']=json.loads(o['interaction'])
    if o.get('local_proxy'):r['boxes']=json.loads(o['local_proxy'])
    if o.type in ('MESH','FONT','CURVE','SURFACE'):
        b=[m@Vector(x) for x in ev.bound_box]
        r['bounds']=[tidy(map(min,zip(*b))),tidy(map(max,zip(*b)))]
        r['materials']=[s.material.name if s.material else '' for s in ev.material_slots]
        if o.type=='FONT':r['text']=o.data.body
    if o.type=='LIGHT':
        data=ev.data
        r['lamp']=dict(kind=data.type,color=tidy(data.color),energy=data.energy,base=data.get('base_energy',data.energy),size=getattr(data,'size',1.),radius=getattr(data,'shadow_soft_size',0.),angle=getattr(data,'angle',0.),specular=data.specular_factor)
    if o.type=='CAMERA':
        c=ev.data
        r['camera']=dict(kind=c.type,lens=c.lens,sensor_width=c.sensor_width,sensor_height=c.sensor_height,sensor_fit=c.sensor_fit,shift=[c.shift_x,c.shift_y],near=c.clip_start,far=c.clip_end,scale=c.ortho_scale,focus=c.dof.focus_distance)
    return r
def index():
    visible=[o for o in objects if onscreen(o) or o.type=='CAMERA']
    md=[setup(o) for o in visible]
    deps=[]
    for kind,seq in [('image',bpy.data.images),('font',bpy.data.fonts),('library',bpy.data.libraries)]:
        for a in seq:
            if not a.filepath or a.filepath=='<builtin>':continue
            f=Path(bpy.path.abspath(a.filepath)).resolve()
            packed=bool(getattr(a,'packed_file',None));exists=f.is_file()
            raw=a.packed_file.data if packed else None
            deps.append(dict(kind=kind,name=a.name,path=a.filepath,bytes=len(raw) if packed else f.stat().st_size if exists else 0,sha256=hashlib.sha256(raw).hexdigest() if packed else sha(f) if exists else None,packed=packed,missing=not(packed or exists),size=list(a.size) if kind=='image' else [],colorspace=a.colorspace_settings.name if kind=='image' else '',users=a.users))
    g=[o for o in visible if o.type=='MESH']
    meshes={o.data for o in g}
    boxes=Counter(b[-1] for r in md for b in r.get('boxes',[]))
    actions=[r['action'] for r in md if r.get('action')]
    by_kind=Counter(a.get('interaction_type',a.get('role',a.get('type',a.get('mode','?')))) for a in actions)
    bounds=defaultdict(list)
    for x in md:
        if 'bounds' in x:bounds[x.get('building_id','Global')].append(x['bounds'])
    def box(b):
        v=np.asarray(b)
        low=v[:,0].min(0);high=v[:,1].max(0)
        return {'min':tidy(low),'max':tidy(high),'size':tidy(high-low)}
    mats={m for x in md for m in x.get('materials',[]) if m}
    def tally(meshes):
        return dict(vertices=sum(len(m.vertices) for m in meshes),triangles=sum(len(m.loops)-2*len(m.polygons) for m in meshes))
    src=Path(bpy.data.filepath);packed=src.stem.endswith('_Packed')
    fp=P/'reports/raw'/k
    fp.mkdir(exist_ok=True,parents=True)
    images=[d for d in deps if d['kind']=='image']
    keys=Counter(p for o in visible for p in o.keys())
    sig=hashlib.sha256(json.dumps(md,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    def mesh_hash(m):
        h=hashlib.sha256()
        for a,key,t,n in [(m.vertices,'co',np.float32,3),(m.loops,'vertex_index',np.int32,1),(m.polygons,'material_index',np.int32,1)]+[(u.data,'uv',np.float32,2) for u in m.uv_layers]:
            b=np.empty(len(a)*n,t)
            a.foreach_get(key,b)
            h.update(b)
        return h.hexdigest()
    mh=hashlib.sha256(json.dumps({m.name:mesh_hash(m) for m in meshes},sort_keys=True).encode()).hexdigest()
    result=dict(school=k,version=SCHOOLS[k][1],input=str(src),sha256=sha(src),size=src.stat().st_size,mtime_ns=src.stat().st_mtime_ns,blender=bpy.app.version_string,
        scene=scene.name,render_engine=scene.render.engine,camera=scene.camera.name if scene.camera else '',render_size=[scene.render.resolution_x,scene.render.resolution_y],view=[scene.view_settings.view_transform,scene.view_settings.look,scene.view_settings.exposure,scene.view_settings.gamma,scene.display_settings.display_device],
        system=scene.unit_settings.system,metres_per_unit=scene.unit_settings.scale_length,axis='Blender XYZ, +Z up, +Y inward, gate at origin. Runtime (x,z,-y).',state={a:serial(scene.get(a)) for a in scene.keys() if isinstance(scene.get(a),(int,float,str,bool)) and len(str(scene.get(a)))<1200},
        all_objects=len(objects),all_types=Counter(o.type for o in objects),active_objects=len(md),types=Counter(o.type for o in visible),unique_meshes=len(meshes),all_datablock_meshes=len(bpy.data.meshes),
        unique=tally(meshes),instances=tally([o.data for o in g]),bounds=box(list(chain.from_iterable(bounds.values()))),buildings={k0:box(b) for k0,b in bounds.items()},categories=Counter(o.get('category','-') for o in visible),variants=Counter(o.get('variant','Base') for o in visible),
        mods=Counter(m.type for o in g for m in o.modifiers),shape_keys=sum(m.shape_keys!=None for m in meshes),instances_collection=sum(o.instance_type=='COLLECTION' for o in visible),uv_layers=Counter(len(m.uv_layers) for m in meshes),attributes=Counter(a.name for m in meshes for a in m.attributes),colors=Counter(str([(a.name,a.domain,a.data_type) for a in m.color_attributes]) for m in meshes),
        objects_with_override=sum(any(s.link=='OBJECT' for s in o.material_slots) for o in g),mirrors=sum(o.matrix_world.to_3x3().determinant()<0 for o in g),mesh_signature=mh,object_signature=sig,
        materials=len(mats),shader_graphs=sum(bool(m.node_tree) for m in bpy.data.materials if m.name in mats),material_datablocks=len(bpy.data.materials),texture_count=len(images),texture_bytes=sum(d['bytes'] for d in images),texture_max=max((d['size'] for d in images),key=lambda sz:sz[0]*sz[1],default=None),dependencies=deps,missing=[d['path'] for d in deps if d['missing']],
        collisions=sum(boxes.values()),collision_kinds=boxes,dynamic_objects=len(actions),actions=by_kind,mechanisms=Counter(a['mode'] for a in actions),light_types=Counter(o.data.type for o in visible if o.type=='LIGHT'),camera_count=sum(o.type=='CAMERA' for o in visible),
        attributes_object=keys,inactive_count=len(objects)-len(visible))
    if not packed:
        dump(fp/'objects.json',md,None)
        dump(fp/'materials.json',sorted(mats))
        dump(P/'reports/upstream'/(k+'_cameras.json'),[r for r in md if r['type']=='CAMERA'])
        dump(fp/'inactive.json',[[o.name,o.get('category',''),o.get('variant','Base'),o.visible_get(),o.hide_render] for o in objects if not onscreen(o) and o.type!='CAMERA'],None)
    dump(fp/('packed.json' if packed else 'master.json'),result)
    print('INSPECT',src.name,result['active_objects'],len(mats),len(meshes),mh,sig,result['missing'],flush=True)
index()
