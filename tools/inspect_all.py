from sources import *
for k in [i for i in sys.argv if i in SCHOOLS] or SCHOOLS:
    dest=P/'reports/raw'/k
    for packed in (False,True):
        if '--force' in sys.argv or not (dest/('packed.json' if packed else 'master.json')).is_file():
            blender(k,'blender/inspect_source.py',packed=packed,flag='_packed' if packed else '')
    m,p=[json.loads((dest/(n+'.json')).read_text(encoding='utf-8')) for n in ['master','packed']]
    matched={key:m[key]==p[key] for key in ['object_signature','mesh_signature','active_objects','collisions','dynamic_objects','materials','camera_count']}
    matched['image_content']={r['name']:r['sha256'] for r in m['dependencies'] if r['kind']=='image'}=={r['name']:r['sha256'] for r in p['dependencies'] if r['kind']=='image'}
    m['packed_verification']={'path':p['input'],'sha256':p['sha256'],'matched':matched,'dependencies_missing':p['missing']}
    dump(P/'reports'/(k+'_inventory.json'),m)
    print(k,matched,flush=True)
