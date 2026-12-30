"""Run from the project root after pages.gd. The Web template never receives a campus PCK."""
from pathlib import Path
from hashlib import sha256
import gzip, io, json, re, shutil, sys, zipfile, zlib
from PIL import Image
from fontTools import subset
from fontTools.ttLib import TTFont
from check import verify

W = Path('.work/web012')
D = Path('dist/web')
P = Path('tools/web')
V = re.search(r'^config/version="([0-9.]+)"',Path('project.godot').read_text('utf8'),re.M)[1]
M = {'version': V, 'engine':'f14aeaade8be75c72fde6cce49abb9dc51e9ed5f','packages':{}}
(D/'blocks').mkdir(parents=True, exist_ok=True)
digest = lambda b: sha256(b).hexdigest()

def add(key, files, priority, deps=(), bounds=None, **extra):
    raw = bytearray()
    items = []
    for k, b in sorted(files.items()):
        if isinstance(b, Path):
            b = b.read_bytes()
        items.append([k, len(raw), len(b)])
        raw.extend(b)
    chunks = []
    # Keep placement-specific rows out of large, reusable geometry blocks.
    ends = [len(raw)]
    if len(items)==2 and items[0][0].endswith('.res') and items[0][2]>=500_000:
        ends.insert(0,items[0][2])
    start=0
    while start<len(raw):
        stop=min(start+4_000_000,ends[0])
        part=raw[start:stop]
        start=stop
        if stop==ends[0]:ends.pop(0)
        data = gzip.compress(part, compresslevel=3, mtime=0)
        compressed = len(data)<len(part)*.96
        if not compressed:
            data = part
        h = digest(data)
        out = D/'blocks'/h
        if not out.exists() or digest(out.read_bytes())!=h:
            out.write_bytes(data)
        chunks.append([h,len(data),len(part),int(compressed)])
    M['packages'][key] = dict(bytes=len(raw), hash=digest(raw), priority=priority, dependencies=list(deps),
                              bounds=bounds, files=items, chunks=chunks, **extra)

def listing(patterns):
    return {p.as_posix():p for pat in patterns for p in sorted(Path('.').glob(pat)) if p.is_file()}

def startup():
    files=listing(['scripts/**/*.gd','localization/*.po','scenes/main/main.tscn','shaders/*.gdshader*',
                   '.godot/global_script_class_cache.cfg','assets/*.bw','assets/fonts/OFL*.txt'])
    files={k:v for k,v in files.items() if not k.endswith('.uid') and not k.startswith('scripts/qa/')}
    config=Path('project.godot').read_text('utf8')
    assert f'config/version="{V}"' in config
    config=config.replace('[rendering]','[rendering]\nrenderer/rendering_method="mobile"\nrenderer/rendering_method.web="mobile"\nrendering_device/driver.web="webgpu"')
    config=config.replace('config/icon="res://assets/crest.svg"','')
    config=config.replace('quality/msaa_3d=1','quality/msaa_3d=0').replace('use_occlusion_culling=true','use_occlusion_culling=false')
    config+='\n[audio]\ngeneral/default_playback_type.web=1\n'
    files['project.godot']=config.encode()
    # Only the Web image uses a subset, built from the four translations and actual place labels.
    glyphs=set(''.join(v.read_text('utf8') for v in files.values() if isinstance(v,Path) and v.suffix in ['.gd','.po']))
    for atlas in Path('assets/schools').glob('*/atlas.bw'):
        glyphs.update(zlib.decompress(atlas.read_bytes()).decode())
    glyphs.update(chr(n) for n in range(32,256))
    for font in sorted(Path('assets/fonts').glob('*.ttf')):
        f=TTFont(font,recalcTimestamp=False)
        s=subset.Subsetter()
        s.populate(text=''.join(sorted(glyphs)))
        s.subset(f)
        target=io.BytesIO()
        f.save(target)
        files[font.as_posix()]=target.getvalue()
    ink='scripts/ui/ink.gd'
    src=files[ink].read_text('utf8')
    src=re.sub(r'const (\w+) = preload\(("res://assets/fonts/.*?")\)',r'static var \1 := web_font(\2)',src)
    files[ink]=(src+'\nstatic func web_font(path:String)->FontFile:\n\tvar f:=FontFile.new()\n\tf.data=FileAccess.get_file_as_bytes(path)\n\treturn f\n').encode()
    files['assets/audio/foley/button.bw']=Path('assets/audio/foley/button.bw')
    add('boot',files,0)
    audio=listing(['assets/audio/field/*.bw','assets/audio/foley/*.bw'])
    del audio['assets/audio/foley/button.bw']
    add('foley',{k:v for k,v in audio.items() if '/foley/' in k},2)
    for k,v in audio.items():
        if '/field/' in k:add('field/'+v.stem,{k:v},4)
    add('motion',listing(['assets/motion/*.mm','assets/motion/*.txt','assets/motion/catalog.json']),4)

def core_files(root,world):
    import numpy as np
    key=root.name
    base=Path('assets/schools')/key
    path=base.as_posix()+'/'
    # Preserve the original roof height values. Max pooling avoids light/rain
    # leaks under thin structures and costs only 8 MiB per 4096² source.
    info=world['roof']
    width,height=int(info['width']),int(info['height'])
    roof=np.fromfile(base/'rain.bw',dtype='<f2').reshape(height,width)
    if width>=4096 and height>=4096:
        roof=roof.reshape(height//2,2,width//2,2).max(axis=(1,3))
        info.update(width=width//2,height=height//2,bytes=roof.nbytes)
    add(key+'/rain',{path+'rain.bw':roof.tobytes()},2,school=key)
    files={path+f:base/f for f in ('seats.bw','basins.bw','grid010.bw','edges.bw')}
    files[path+'world.bw']=zlib.compress(json.dumps(world,ensure_ascii=False,separators=(',',':')).encode(),5)
    files[f'assets/audio/{key}.bw']=Path(f'assets/audio/{key}.bw')
    add(key+'/world',files,0,school=key,spawn=world['spawn'])

def school(root):
    key=root.name
    base=Path('assets/schools')/key
    path=base.as_posix()+'/'
    world=json.loads(zlib.decompress((root/'world.bw').read_bytes()))
    assert world['school']==key
    mat=Path('assets/materials')/key
    lib=json.loads((mat/'library.json').read_bytes())
    textures={}
    low={}
    for name,r in list(lib['materials'].items())+[('_sky',lib['colors'])]:
        paths=[r[k][6:] for k in ('texture','normal','grain_map','cloud_map') if r.get(k)]
        textures[name]=paths
        for p in paths:
            if p in low: continue
            with Image.open(p) as im:
                im.thumbnail((96,96),Image.Resampling.LANCZOS)
                buf=io.BytesIO()
                im.save(buf,'PNG')
                low[p]=buf.getvalue()
            add('hd/'+p,{p+'.hd':Path(p)},6,school=key)
    low[(mat/'library.json').as_posix()]=mat/'library.json'
    add(key+'/materials',low,1,school=key)
    add(key+'/map',{path+f:base/f for f in ('atlas.bw','walk.bw')},2)
    # Only the spatial index stays resident. Load the draw list, actuator specs
    # and local collision boxes with their own room, never all at spawn.
    catalog={}
    groups={}
    for p in world['pages']:
        k=p['path'][6:]
        room=int(p['room'])
        kind=p['kind']
        name=world['rooms'][room] if room>=0 else ['Outdoor','0','Grid']
        group=groups.setdefault(name[0],{}).setdefault(str(name[1]),{}).setdefault(name[2],[])
        group.append(k)
        meta={a:p.pop(a) for a in ('rows','moving','boxes')}
        maps={t for _,row in meta['rows'] for idx in row[1] for t in textures.get(world['materials'][int(idx)][0],())}
        payload=json.dumps(meta,ensure_ascii=False,separators=(',',':')).encode()
        for level in ('path','preview'):
            if level not in p:continue
            token=p[level][6:]
            assets={token+'.rows':payload}
            if meta['rows']:assets[token]=root/Path(token).name
            priority={'physics':0,'fixture':1,'shell':2,'room':3,'canopy':4}.get(kind,5)
            add(token,assets,priority,[key+'/world'],p['center']+p['half'],school=key,room=name,kind=kind,
                level=level,textures=sorted(maps))
            catalog[token]=M['packages'].pop(token)
    info=json.dumps({'packages':catalog,'buildings':groups},ensure_ascii=False,separators=(',',':')).encode()
    add(key+'/catalog',{'catalog':info},0,school=key,catalog=True)
    core_files(root,world)
    deps=[key+'/'+s for s in ['world','materials','map','rain','catalog']]+['foley']
    for f in world['banks']:
        name=Path(f).name
        add(f[6:],{f[6:]:root/name},1,[key+'/world'],school=key)
        deps.append(f[6:])
    maps={t for _,row in world['draws'] for idx in row[1] for t in textures.get(world['materials'][int(idx)][0],())}
    add(key,{},1,deps,school=key,textures=sorted(maps))

def template():
    z=next((W/'hogdot/bin').glob('*template_release*nothreads*.zip'))
    with zipfile.ZipFile(z) as archive:
        names=archive.namelist()
        for name in names:
            if name.endswith('.wasm'):
                add('wasm',{'engine':archive.read(name)},0)
            elif name.endswith('.js') and 'service.worker' not in name:
                (D/Path(name).name).write_bytes(archive.read(name))
    for f in ['LICENSE.txt','COPYRIGHT.txt']:
        shutil.copyfile(W/'hogdot'/f,D/f)
    assert 'bwWasm' in (D/'godot.js').read_text('utf8')
    mt=z.with_name(z.name.replace('.nothreads',''))
    if mt.exists():
        with zipfile.ZipFile(mt) as archive:
            add('wasm-mt',{'engine':archive.read('godot.wasm')},0)
            (D/'godot-mt.js').write_bytes(archive.read('godot.js'))
            for name in ('godot.audio.worklet.js','godot.audio.position.worklet.js'):
                (D/name.replace('godot.','godot-mt.')).write_bytes(archive.read(name))

def shell():
    for f in ['index.html','main.js','manager.js','_headers']:
        shutil.copyfile(P/f,D/f)
    rev=digest(json.dumps(M,sort_keys=True).encode()+b''.join(p.read_bytes() for p in sorted(D.glob('*.js')) if p.name!='sw.js')+(D/'index.html').read_bytes())
    (D/'sw.js').write_text((P/'sw.js').read_text('utf8').replace('__REVISION__',rev),'utf8')

def retire():
    # Only move our own intact, hash-named blocks. Keep rollback data outside the site.
    from check import expand
    keep={c[0] for p in expand(D,M['packages']).values() for c in p['chunks']}
    saved=W/'oldblocks'
    saved.mkdir(exist_ok=True)
    for path in (D/'blocks').iterdir():
        if path.name in keep or not re.fullmatch('[0-9a-f]{64}',path.name):continue
        if path.is_file() and not path.is_symlink() and digest(path.read_bytes())==path.name:
            path.replace(saved/path.name)

if __name__=='__main__':
    if '--quick' in sys.argv:
        M=json.loads((W/'data.json').read_bytes())
        for key in ['hanasakigawa','haneoka','tsukinomori']:
            root=W/'zones'/key
            world=json.loads(zlib.decompress((root/'world.bw').read_bytes()))
            for p in world['pages']:
                for a in ('rows','moving','boxes'):p.pop(a)
            core_files(root,world)
    else:
        for name in ['hanasakigawa','haneoka','tsukinomori']:
            school(W/'zones'/name)
        (W/'data.json').write_text(json.dumps(M),'utf8')
    startup()
    if '--assets' not in sys.argv:
        template()
        shell()
        (D/'manifest.json').write_text(json.dumps(M,separators=(',',':'),ensure_ascii=False),'utf8')
        retire()
        verify(D)
