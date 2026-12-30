"""Match exact GPU material ID codes to the unfiltered ID pass of each campus view.

Generate swatches with inspect_tiles.gd first. The colour pass is never used to guess IDs.
Requires numpy and Pillow. All writes go under --output (default: reports).
"""
from pathlib import Path
import argparse,json
from collections import defaultdict
import numpy as np
from PIL import Image

SCHOOLS=('hanasakigawa','haneoka','tsukinomori')

def read(path):
    return json.loads(Path(path).read_text(encoding='utf8'))

def encode(a):
    value=np.asarray(a,dtype=np.int32)
    return (value[...,0]<<16)|(value[...,1]<<8)|value[...,2]

def capture(path):
    with Image.open(path) as image:
        return np.asarray(image.convert('RGB'))

def audited_views(root,shots,refs,frame):
    report={
        'scope':'Exact non-antialiased material ID pass from the Godot camera. Openings and transparent layers show their frontmost ID. Any comparison within this mask includes lighting, transparency, registration and geometry as well as material differences.',
        'threshold':'Eight or more exact pixels in one image for a cited school view. All materials have a separate real Vulkan tile.',
        'source_filename':frame,
        'schools':{}
    }
    for slug in SCHOOLS:
        base=root/'reports'/'material_swatches'/slug
        samples=read(base/'index.json')
        library=read(root/'assets'/'materials'/slug/'library.json')
        recipes=library['materials']
        if set(samples)!=set(recipes):raise ValueError(f'{slug} has outdated swatches')
        rgb=encode([sample['id_rgb8'] for sample in samples.values()])
        if len(np.unique(rgb))!=len(samples):raise ValueError(f'{slug} ID collision')
        order=np.argsort(rgb)
        sorted_rgb=rgb[order]
        names=[list(samples)[i] for i in order]
        seen=defaultdict(list)
        views=[]
        # Build a bounded exact lookup, reserving index 0 for sky or unrecognised pixels.
        lookup=np.zeros(1<<24,dtype=np.uint16)
        lookup[sorted_rgb]=np.arange(1,len(names)+1,dtype=np.uint16)
        for folder in sorted((shots/slug).glob('*')):
            if not folder.is_dir() or not (folder/'godot_id.png').is_file():continue
            game=folder/frame
            source=refs/slug/folder.name/'blender_reference.png'
            if not game.exists() or not source.exists():
                raise FileNotFoundError(f'Incomplete view {slug} {folder.name}')
            labels=lookup[encode(capture(folder/'godot_id.png'))]
            first=capture(source)
            second=capture(game)
            if labels.shape!=second.shape[:2] or first.shape!=second.shape:
                raise ValueError(f'Clashing image sizes for {slug} {folder.name}')
            ids=labels.ravel()
            buckets=len(names)+1
            count=np.bincount(ids,minlength=buckets)
            diff=second.astype(np.float32)-first
            means=np.stack([np.bincount(ids,weights=diff[:,:,i].ravel(),minlength=buckets) for i in range(3)],axis=1)/np.maximum(1,count[:,None])
            mae=np.bincount(ids,weights=np.abs(diff).mean(axis=2).ravel(),minlength=buckets)/np.maximum(1,count)
            for ix in np.where(count[1:]>=8)[0]:
                seen[names[ix]].append({'camera':folder.name,'pixels':int(count[ix+1]),'bias_rgb8':means[ix+1].round(2).tolist(),'mean_absolute_rgb8':float(round(mae[ix+1],2))})
            views.append({'camera':folder.name,'materials_with_8_pixels':int((count[1:]>=8).sum()),'sky_or_unassigned_pixels':int(count[0]),'pixels':int(ids.size),'mean_absolute_rgb8':round(float(np.abs(diff).mean()),3)})
        if not views:raise FileNotFoundError(f'no ID passes found for {slug}')
        total=len(seen)
        report['schools'][slug]={
            'source_sha256':library['source_sha256'],
            'recipes':len(samples),'exact_swatches':len(samples),'unique_id_codes':len(sorted_rgb),
            'materials_confirmed_in_views':total,'views':views,
            'materials':{name:{'uid':recipes[name]['uid'],**sample,'views':sorted(seen.get(name,[]),key=lambda v:-v['pixels'])} for name,sample in samples.items()}}
        print(f'{slug} {len(views)} views, {total}/{len(samples)} recipes exactly identified in the scene')
    return report

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[2])
    parser.add_argument('--shots',type=Path)
    parser.add_argument('--references',type=Path)
    parser.add_argument('--image',default='godot_render.png')
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    root=args.root.resolve()
    photos=root/'reports'/'comparison'
    dst=args.output or root/'reports'
    dst.mkdir(parents=True,exist_ok=True)
    data=audited_views(root,args.shots or photos,args.references or photos,args.image)
    (dst/'material_views.json').write_text(json.dumps(data,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf8')
    if args.image=='godot_render.png' and dst.resolve()==(root/'reports').resolve():
        from evidence import make_links
        make_links(root)

if __name__=='__main__':main()

