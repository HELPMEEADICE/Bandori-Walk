"""Read Blender node trees recursively. Never save or unpack to a source project.
blender --factory-startup -b input.blend --python-exit-code 1 -P extract_blender.py -- school [dest]
"""
import sys, bpy, json, os, hashlib, re, datetime, time, math
from pathlib import Path
from collections import Counter, defaultdict
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--")+1:]
SCHOOL = ARGS[0]
ROOT = Path(ARGS[1]).resolve() if len(ARGS)>1 else Path(__file__).resolve().parents[2]
SRC = Path(bpy.data.filepath)
UPSTREAM = next(p for p in SRC.parents if (p/'assets').is_dir() and (p/'blender').is_dir())
REPORTS = ROOT/'reports'/'material_sources'
DEST = ROOT/'assets'/'materials'/SCHOOL
for d in [REPORTS,DEST]:
    d.mkdir(parents=True, exist_ok=True)
SC = bpy.context.scene
def val(x):
    if isinstance(x, (int, bool, str)) or x is None: return x
    if isinstance(x, float): return x if math.isfinite(x) else str(x)
    if hasattr(x,'to_dict'): return {k:val(v) for k,v in x.to_dict().items()}
    if hasattr(x,'to_list'): return [val(v) for v in x.to_list()]
    if isinstance(x,bpy.types.ID): return dict(name=x.name_full,type=x.bl_rna.identifier)
    try: return [val(v) for v in x]
    except TypeError: return str(x)
def custom(x):
    return {k:val(v) for k,v in x.items() if k!='_RNA_UI'}
def props(x,names):
    return {k:val(getattr(x,k)) for k in names.split() if hasattr(x,k)}
def rna(x):
    skip = set('rna_type type name label select location location_absolute dimensions width height parent icon image internal_links inputs outputs node_tree color use_custom_color links show_options hide show_texture show_preview is_active_output bl_icon bl_description bl_idname bl_label bl_static_type'.split())
    return {p.identifier:val(getattr(x,p.identifier)) for p in x.bl_rna.properties
            if p.identifier not in skip and p.type not in ('POINTER','COLLECTION') and not p.identifier.startswith('bl_')}
def dump(obj,path):
    path.write_text(json.dumps(obj, ensure_ascii=False, separators=(',',':'),allow_nan=False), encoding='utf-8')
def drivers(x):
    result=[]
    if x.animation_data:
        for d in x.animation_data.drivers:
            result.append(dict(path=d.data_path,index=d.array_index,type=d.driver.type,expr=d.driver.expression,valid=d.is_valid,
                variables=[dict(name=v.name,type=v.type,targets=[props(a,'id id_type data_path bone_target transform_type transform_space rotation_mode') for a in v.targets]) for v in d.driver.variables]))
    return result
images={}
def read_texture(im):
    if im.name in images: return im.name
    a=props(im,'name source filepath file_format channels size alpha_mode depth is_float is_multiview')
    a.update(color_space=im.colorspace_settings.name,pack=bool(im.packed_file),custom=custom(im))
    source=Path(bpy.path.abspath(im.filepath, library=im.library)).resolve()
    data=None
    if im.packed_file:
        data=im.packed_file.data
    elif source.is_file():
        # Never incorporate reference screenshots or analysis images.
        if not source.is_relative_to((UPSTREAM/'assets').resolve()):
            raise ValueError(f"Texture outside upstream assets: {source}")
        data=source.read_bytes()
        a['modified_utc']=datetime.datetime.fromtimestamp(source.stat().st_mtime,datetime.timezone.utc).isoformat()
    if data:
        sha=hashlib.sha256(data).hexdigest()
        ext=source.suffix.lower()
        if ext not in ('.png','.jpg','.jpeg','.webp','.exr','.hdr'): raise ValueError(f"Unexpected texture format {source}")
        stem=re.sub('[^a-zA-Z0-9_-]','_',source.stem)[:48].strip('_')
        target=DEST/(stem+'_'+sha[:12]+ext)
        if not target.exists() or hashlib.sha256(target.read_bytes()).hexdigest()!=sha:
            target.write_bytes(data)
        a.update(bytes=len(data),sha256=sha,source_absolute=source.as_posix(),asset='res://'+target.relative_to(ROOT).as_posix())
    else:
        a['missing']=True
    images[im.name]=a
    return im.name
def socket(s):
    r=props(s,'name identifier type enabled is_linked default_value')
    if s.is_linked and not s.is_output:
        r['from']=[(link.from_node.name,list(link.from_node.outputs).index(link.from_socket)) for link in s.links]
    return r
trees={}
attrs=set()
def tree(t,key):
    if not t or key in trees: return key if t else None
    nodes={}
    trees[key]=dict(name=t.name,type=t.bl_idname,nodes=nodes,drivers=drivers(t),links=[(l.from_node.name,list(l.from_node.outputs).index(l.from_socket),l.to_node.name,list(l.to_node.inputs).index(l.to_socket)) for l in t.links])
    for n in t.nodes:
        a=dict(type=n.type,idname=n.bl_idname,label=n.label,inputs=[socket(i) for i in n.inputs],outputs=[socket(o) for o in n.outputs],settings=rna(n),custom=custom(n))
        if hasattr(n,'is_active_output'):a['active']=n.is_active_output
        if hasattr(n,'color_ramp'):
            r=n.color_ramp
            a['ramp']=dict(interpolation=r.interpolation,hue_interpolation=r.hue_interpolation,color_mode=r.color_mode,elements=[(e.position,list(e.color)) for e in r.elements])
        if hasattr(n,'mapping') and hasattr(n.mapping,'curves'):
            m=n.mapping
            a['curve']=dict(config=rna(m),curves=[[props(p,'location handle_type') for p in c.points] for c in m.curves])
        if hasattr(n,'node_tree') and n.node_tree:
            a['group']=tree(n.node_tree,'group/'+n.node_tree.name)
        if hasattr(n,'image') and n.image:
            a['image']=read_texture(n.image)
        if n.type=='ATTRIBUTE':attrs.add(n.attribute_name)
        if n.type=='VERTEX_COLOR':attrs.add(n.layer_name)
        nodes[n.name]=a
    return key
materials={}
byname={}
for mat in bpy.data.materials:
    label=mat.name
    ident=SCHOOL+'/'+hashlib.sha256((SCHOOL+'|'+label).encode('utf-8')).hexdigest()[:18]
    byname[label]=ident
    info=props(mat,'name diffuse_color metal_source metallic roughness specular_intensity specular_color surface_render_method use_transparency_overlap use_backface_culling use_backface_culling_shadow use_backface_culling_lightprobe use_screen_refraction use_raytrace_refraction use_transparent_shadow displacement_method max_vertex_displacement thickness_mode pass_index users')
    info.update(uid=ident,custom=custom(mat),drivers=drivers(mat),tree=tree(mat.node_tree,'material/'+label),users_slots=0,render_slots=0,example=[],object_override_slots=0)
    materials[ident]=info

world=SC.world
colors=dict(view=props(SC.view_settings,'view_transform look exposure gamma use_curve_mapping white_balance_temperature white_balance_tint use_white_balance'),display=SC.display_settings.display_device,
            render=props(SC.render,'engine resolution_x resolution_y resolution_percentage film_transparent pixel_aspect_x pixel_aspect_y use_compositing'),
            world=props(world,'name color') if world else None, world_tree=tree(world.node_tree,'world') if world else None,
            compositor=tree(getattr(SC,'compositing_node_group',None),'compositor'),
            cycles=props(SC.cycles,'samples use_denoising max_bounces diffuse_bounces glossy_bounces transparent_max_bounces ao_bounces ao_bounces_render'))
attribs={}
lamp_types=Counter()
suns=[]
geonodes={}
uv=Counter()
vertex=Counter()
for o in SC.objects:
    if o.type=='LIGHT':
        l=o.data
        lamp_types[l.type]+=1
        if l.type=='SUN':
            suns.append(dict(name=o.name,mat=val(o.matrix_world),light=props(l,'energy color angle diffuse_factor specular_factor use_shadow'),hidden=o.hide_render,custom=custom(o),drivers=drivers(l)))
    if o.type not in ('MESH','FONT','CURVE','SURFACE','META','CURVES'):continue
    if o.type=='MESH':
        for u in o.data.uv_layers:uv[u.name]+=1
        for v in o.data.color_attributes:vertex[v.name]+=1
    for mod in o.modifiers:
        if mod.type=='NODES' and mod.node_group:geonodes[o.name]=tree(mod.node_group,'geometry/'+mod.node_group.name)
    for i,sl in enumerate(o.material_slots):
        if sl.material is None:continue
        m=materials[byname[sl.material.name]]
        m['users_slots']+=1
        if sl.link=='OBJECT':m['object_override_slots']+=1
        if not o.hide_render:
            m['render_slots']+=1
            if len(m['example'])<3:m['example'].append((o.name,i,sl.link))
    att={a:val(o[a]) for a in attrs if a and a in o}
    if att: attribs[o.name]=att
colors.update(suns=suns,light_types=dict(lamp_types))
deps={}
for mid,m in materials.items():
    groups=set();textures=set();node_types=set();used_attrs=set()
    def walk(tree_id):
        if not tree_id: return
        for n in trees[tree_id]['nodes'].values():
            node_types.add(n['type'])
            if 'image' in n:textures.add(n['image'])
            if n.get('group') and n['group'] not in groups:
                groups.add(n['group']);walk(n['group'])
            if n['type']=='ATTRIBUTE':used_attrs.add(n['settings']['attribute_name'])
            if n['type']=='VERTEX_COLOR':used_attrs.add(n['settings']['layer_name'])
    walk(m['tree'])
    deps[mid]=dict(name=m['name'],textures=sorted(textures),node_types=sorted(node_types),groups=sorted(groups),attributes=sorted(used_attrs))
meta=dict(school=SCHOOL,source=SRC.as_posix(),source_bytes=SRC.stat().st_size,modified_utc=datetime.datetime.fromtimestamp(SRC.stat().st_mtime,datetime.timezone.utc).isoformat(),
          sha256=hashlib.sha256(SRC.read_bytes()).hexdigest(),blender=bpy.app.version_string,colors=colors,geometry_nodes=geonodes,uv=uv,color_attributes=vertex,
          attribute_names=sorted(attrs),attribute_objects=attribs)
dump(dict(meta=meta,materials=materials,images=images,trees=trees,dependencies=deps),REPORTS/(SCHOOL+'.json'))
print('RESULT',SCHOOL,len(materials),len(trees),len(images),len(attrs),len(attribs),len(geonodes),flush=True)
print('NODES',Counter(n['type'] for t in trees.values() for n in t['nodes'].values()),flush=True)
print('ATTRS',sorted(attrs),'UV',uv,'COLOR',vertex,flush=True)
print('MISSING',[k for k,t in images.items() if t.get('missing')],flush=True)
