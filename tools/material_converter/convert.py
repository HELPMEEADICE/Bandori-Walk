"""Read-only Blender extraction, recipe conversion, Godot texture import and audit.

All outputs are under the project root. Input hashes are checked before and after
Blender. Select just one --school for an incremental extraction. Use --compile-only
to reuse existing reports/material_sources caches. Godot import is opt-in, because
the main game may have its own asset import or a running editor.
"""
from pathlib import Path
import argparse, hashlib, json, os, shutil, subprocess, sys
from collections import Counter
SCHOOLS={
    'hanasakigawa':('Hanasakigawa','Hanasakigawa'),
    'haneoka':('Haneoka/Project_Haneoka','Haneoka'),
    'tsukinomori':('Tsukinomori','Tsukinomori')
}
TOOLS=Path(__file__).resolve().parent

def digest(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()

def read(path):
    return path.read_text(encoding='utf8')

def data(path):
    return json.loads(read(path))

def executable(path,name):
    found=shutil.which(str(path))
    if not found:raise FileNotFoundError(f'Set --{name} to the installed {name} executable')
    return found

def check(root):
    reports=root/'reports'
    base=data(reports/'blender_materials.json')
    graph=data(reports/'shader_graphs.json')
    deps=data(reports/'material_dependencies.json')
    palettes=data(reports/'palette_slots.json')
    materials=set()
    audit={}
    for slug,items in base.items():
        inputs=items['materials'];meta=items['meta']
        lib=data(root/'assets'/'materials'/slug/'library.json')
        recipes=lib['materials']
        if meta['sha256']!=lib['source_sha256']:raise ValueError('Mismatched source '+slug)
        if {r['uid'] for r in recipes.values()}!=set(inputs):raise ValueError('Missing material '+slug)
        files=set()
        images=deps[slug]['images']
        channels=Counter()
        methods=Counter()
        for label,image in images.items():
            if image.get('missing') or not image.get('asset','').startswith('res://assets/materials/'+slug+'/'):
                raise ValueError('Missing or cross-campus texture '+label)
            path=root/image['asset'][6:]
            if not path.resolve().is_relative_to((root/'assets'/'materials'/slug).resolve()):raise ValueError(path)
            if digest(path)!=image['sha256']:raise ValueError('Texture hash mismatch '+str(path))
            files.add(image['asset'])
            channels[image['color_space']]+=1
        for label,r in recipes.items():
            key=r['uid']
            if key in materials or inputs[key]['name']!=label or not key.startswith(slug+'/'):raise ValueError('Duplicate ID '+key)
            materials.add(key)
            method=r['shader']
            if not (root/'shaders'/(method+'.gdshader')).is_file():raise ValueError('Missing shader '+method)
            methods[method]+=1
            for key_tex in ('grain_map','texture','normal'):
                if key_tex in r and r[key_tex] not in files:raise ValueError((label,key_tex,r[key_tex]))
            if r.get('slot')!=palettes[slug].get(label):raise ValueError('Mismatched palette slot '+label)
            if inputs[key]['tree'] not in graph[slug] or key not in deps[slug]['materials']:raise ValueError('Missing graph '+key)
        if lib['colors'].get('cloud_map') and lib['colors']['cloud_map'] not in files:raise ValueError('Cloud image missing')
        if len(set(palettes[slug].values()))!=len(palettes[slug]):raise ValueError('Duplicate palette slot '+slug)
        audit[slug]={
            'source':meta['sha256'],'source_materials':len(inputs),
            'active_materials':sum(m['render_slots']>0 for m in inputs.values()),
            'object_slot_overrides':sum(m['object_override_slots'] for m in inputs.values()),
            'recipes':len(recipes),'runtime_shader_recipes':dict(methods),
            'shader_trees':len(graph[slug]),'nodes':sum(len(t['nodes']) for t in graph[slug].values()),
            'node_drivers':sum(len(t['drivers']) for t in graph[slug].values()),
            'shader_groups':sum(k.startswith('group/') for k in graph[slug]),
            'geometry_nodes':len(meta['geometry_nodes']),
            'image_sha256_checks':len(images),'file_count':len(files),'colour_spaces':dict(channels),
            'normal_bindings':sum('normal' in v for v in recipes.values()),
            'drh_bindings':sum('grain_map' in v for v in recipes.values()),
            'palette_size':len(palettes[slug]),'slot_ceiling':max(palettes[slug].values(),default=-1)
        }
        print(slug,len(recipes),'recipes',len(images),'hash-checked images')
    (reports/'material_integrity.json').write_text(json.dumps(audit,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print('Checked',len(materials),'unique source IDs.')

def run(cmd,root):
    print('Running',*map(str,cmd),flush=True)
    subprocess.run(list(map(str,cmd)),cwd=root,check=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=TOOLS.parents[1])
    parser.add_argument('--source-base',type=Path,default=Path('C:/oss'))
    parser.add_argument('--school',choices=['all',*SCHOOLS],default='all')
    parser.add_argument('--blender',default=os.getenv('BLENDER','blender'))
    parser.add_argument('--godot',default=os.getenv('GODOT','godot'))
    parser.add_argument('--import-textures',action='store_true')
    parser.add_argument('--lossless',action='store_true')
    mode=parser.add_mutually_exclusive_group()
    mode.add_argument('--compile-only',action='store_true')
    mode.add_argument('--validate-only',action='store_true')
    args=parser.parse_args()
    root=args.root.resolve()
    if not (root/'project.godot').is_file() or not (root/'shaders'/'surface.gdshader').is_file():
        parser.error('--root must point to the Godot project containing the campus shaders')
    if args.validate_only:
        check(root);return
    if not args.compile_only:
        blender=executable(args.blender,'blender')
        for slug,(folder,name) in SCHOOLS.items():
            if args.school not in ('all',slug):continue
            blend=(args.source_base/folder/'blender'/'master'/(name+'_Master.blend')).resolve(strict=True)
            before=digest(blend)
            run([blender,'--factory-startup','-b',blend,'-t','4','--python-exit-code','1','-P',TOOLS/'extract_blender.py','--',slug,root],root)
            if digest(blend)!=before:raise RuntimeError('Input changed during read: '+str(blend))
    if not any((root/'reports'/'material_sources').glob('*.json')):
        parser.error('No raw material cache. Run without --compile-only first.')
    run([sys.executable,TOOLS/'compile_graphs.py',root],root)
    if args.import_textures:
        godot=executable(args.godot,'godot')
        editor=[godot,'--headless','--path',root,'--editor','--import']
        run(editor,root)
        run([sys.executable,TOOLS/'import_textures.py',root]+(['--lossless'] if args.lossless else []),root)
        run(editor,root)
    check(root)
if __name__=='__main__':main()

