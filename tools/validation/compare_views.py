"""Compute article 6 comparisons from unaltered Blender and Forward+ camera captures.

Run source_geometry.py and capture_snapshot.py first. Images and raw depth must
already exist side-by-side in reports/comparison/<school>/<id>.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import time
import numpy as np
from PIL import Image

from audit_references import load,save,ROOT,check_reference
from source_geometry import sha,digest_obj
from comparison_metrics import ColourPair, depth_metrics, material_ids, rate, depth_error_map, group_map

RULES = {
    "rgb":"Native paired 8-bit sRGB. No alignment, replacement, blur or exposure matching.",
    "ssim":"Rec.709 encoded luma, Gaussian window 11x11 sigma 1.5, all valid centres, population moments, C1=.01², C2=.03².",
    "psnr_db":"RGB MSE over all pixels and channels. Null only for exact identity (+Infinity).",
    "delta_e76":"Euclidean CIE 1976 L*a*b* distance with sRGB inverse transfer and D65 reference white.",
    "luma":"Rec.709 weighted encoded RGB in [0,1]. Bright >= .90 and dark <= .18 are appearance masks.",
    "luminance":"Rec.709 relative luminance on linearized sRGB.",
    "luma_edges":"Sobel luma step above 10%, matching radius 2 pixels.",
    "depth":"Axial metres. Project evaluated, unbatched, two-sided source triangles independently and compare to resolved Forward+ post-opaque depth. Exclude glazing/water in both depths.",
    "depth_boundaries":"3x3 depth span exceeds both .10m and 3% of local farthest. Precision and recall allow 2 pixels.",
    "opaque_interior":"All shared geometry excluding projected foliage, glazing/water and depth discontinuities. Interior means surface interior, independent of indoor/outdoor scenes.",
    "building_boundaries":"Restrict both depth-edge images to within two pixels of original solid architectural components. Source category list is in each school's buildings.json. Complements the full-view depth bound, including vegetation.",
    "depth_error":"Black for sky. Teal for relative error below 1%, amber for 1 to 5%, red for 5% or more. Magenta indicates absent Godot surface, cyan indicates extra surface.",
    "surface_groups":"Grey for unclassified sunlight, yellow exposed surface, purple sun-occluded, navy sky, green foliage, light blue glazing and dark blue water.",
    "ordering":"Both neighbours visible in both depths, 8px apart horizontally or vertically. Reference depth differs by >.10m and >3%. Check sign.",
    "depth_uncertainty":"Godot uses resolved MSAA depth. Source uses one exact pixel centre. Edge samples, animated foliage, sorted glass, LOD and thin details can differ.",
    "shadows":"Solar occlusion proxy from source meshes, 300m orthographic span, .19m depth bias, glazing/water ignored. A sun-occluded pixel may also receive artificial light or bounce. It is not an exact shadow or GI pass.",
    "material":"Material table lists source footprint plus RGB and Delta E over common ID pixels. ID matches are within 2/255 per encoded channel of the expected linear ID converted to sRGB. IDs can collide. Numeric agreement is a diagnostic, not a strict object count.",
    "colour_groups":"Shader and sun groups use every projected source pixel, including missing game IDs. Glass measures the composite (transmission and reflection).",
    "lpips":"Unavailable offline. No model or pretrained weights installed.",
    "outputs":"side_by_side.png is left Blender/right Godot. overlay.png is a 50% sRGB blend rounded to nearest. difference.png is the unscaled absolute RGB difference.",
}
ENVIRONMENT={
    'hanasakigawa': {
        'outside': [1,2,3,16,21,22,23,24,25,32,33,34,37],
        'threshold': [4,5,11,26,29,30,31,35,36]},
    'haneoka': {
        'outside': [1,2,3,15,20,21,22,27,31,32,38,39,44],
        'threshold': [4,7,8,23,40,41,42,43,45]},
    'tsukinomori': {
        'outside': [1,2,3,4,5,15,21,22,24,26,31,33,34],
        'threshold': [6,7,9,11,23,32,35]},
}


def region(school,key):
    code=int(key.split('_')[0])
    for tag,ids in ENVIRONMENT[school].items():
        if code in ids:return tag
    return 'inside'


def rgb(file,cam):
    with Image.open(file) as im:
        assert im.size==(cam['width'],cam['height']) and im.mode in ('RGB','RGBA')
        if im.mode=='RGBA' and im.getextrema()[-1]!=(255,255):
            raise ValueError(f'Nonopaque capture {file}')
        return np.asarray(im.convert('RGB')).copy()


def verify_game(folder,manifest,cam):
    info=load(folder/'godot_camera.json')
    depth=load(folder/'godot_depth.f32.json')
    assert info['id']==cam['id'] and info['school']==manifest['school']
    assert info['camera_position_error_m']<.0001 and info['forward_error']<.00002
    assert depth['width']==cam['width'] and depth['height']==cam['height']
    for field,tolerance in [('near',1.e-6),('far',.001),('fov',.0001)]:
        assert max(abs(row[field]-cam[field]) for row in (info,depth))<tolerance,(folder,field)
    sun=info.get('sun')
    if isinstance(sun,str):sun=[float(x) for x in sun.strip('()').split(',')]
    sun_error=float(np.linalg.norm(np.asarray(sun)-manifest['sun_direction']))
    assert sun_error<.00005,(folder,sun)
    info['sun_vector_error']=sun_error
    if isinstance(info.get("world"),str):
        vectors=re.findall(r'\(([^()]*)\)',info['world'])
        if len(vectors)!=4:raise ValueError(f"Missing axes for {folder}")
        axes=np.array([[float(x) for x in item.split(',')] for item in vectors])
        err=np.linalg.norm(axes[:3]-cam['basis'],axis=1)
        info['all_axes_max_error_printed']=float(err.max())
        info['origin_error_printed_m']=float(np.linalg.norm(axes[3]-cam['origin']))
        assert err.max()<.00004 and info['origin_error_printed_m']<.0002
    return info


def cameras_of(path):
    return (load(f) for f in sorted(path.glob('*.json')))


def compare(root,manifest,cam,index,script_sig,redo,stats_only):
    folder=root/manifest['school']/cam['id']
    source=check_reference(root,manifest,cam)
    godot=verify_game(folder,manifest,cam)
    geo_meta=load(folder/'geometry.json')
    assert geo_meta['signature']==digest_obj([cam,index['geometry_digest']]),('Reproject source',folder)
    files=['blender_reference.png','blender.json','godot_render.png','godot_depth.f32','godot_camera.json',
           'godot_depth.f32.json','geometry.json','reference_geometry.npz']
    id_map=folder/'godot_id.png'
    if id_map.exists():files.append(id_map.name)
    hashes={f:sha(folder/f) for f in files}
    assert geo_meta['sha256']==hashes['reference_geometry.npz']
    assert source['sha256']==hashes['blender_reference.png']
    signature=digest_obj([script_sig,hashes,index['palette_digest'],index['building_digest'],cam])
    target=folder/'metrics.json'
    if not redo and target.exists():
        stored=load(target)
        if stored['signature']==signature:
            outputs=stored.get('outputs',{})
            if stats_only or (len(outputs)==5 and all((folder/name).is_file() and sha(folder/name)==sig for name,sig in outputs.items())):
                return stored,True
    with np.load(folder/'reference_geometry.npz',allow_pickle=False) as d:
        geo={k:d[k] for k in ['depth','material','sun','owner']}
    expected=geo['material']
    shaders=index['shaders']
    types=shaders[expected]
    vegetation=types==index['codes']['foliage']
    transparent=(types==index['codes']['glazing'])|(types==index['codes']['water'])
    present=expected!=0
    a=rgb(folder/'blender_reference.png',cam)
    b=rgb(folder/'godot_render.png',cam)
    id_pixels=rgb(id_map,cam) if id_map.exists() else None
    matched=material_ids(expected,index['materials'],index['palette'],id_pixels)
    geometry=np.fromfile(folder/'godot_depth.f32',dtype='<f4').reshape((cam['height'],cam['width']))
    pair=ColourPair(a,b)
    image=pair.summary()
    depth=depth_metrics(geo['depth'],geometry,vegetation,transparent,index['building'][geo['owner']])
    material=pair.by_material(expected,index['materials'],matched)
    groups={key:pair.block(types==value) for key,value in index['codes'].items()}
    groups['sun_exposed']=pair.block(geo['sun']==1)
    groups['sun_occluded']=pair.block(geo['sun']==2)
    groups['transparent']=pair.block(transparent)
    groups['highlights']=pair.block(pair.y1>=.90)
    groups['dark']=pair.block(pair.y1<=.18)
    labels=dict(id_pass=bool(id_pixels is not None),expected=int(present.sum()))
    if matched is not None:
        labels.update(matched=int(matched.sum()),fraction=rate(matched,present),
                      opaque_fraction=rate(matched,present&~vegetation&~transparent),
                      glazing_fraction=rate(matched,types==index['codes']['glazing']),
                      foliage_fraction=rate(matched,vegetation))
    outputs={}
    if not stats_only:
        images={'side_by_side.png':np.concatenate((a,b),axis=1),
                'overlay.png':((a.astype(np.uint16)+b+1)//2).astype(np.uint8),
                'difference.png':pair.pixel_abs,
                'depth_error.png':depth_error_map(geo['depth'],geometry),
                'surface_groups.png':group_map(index['codes'],types,geo['sun'])}
        for name,pixels in images.items():
            Image.fromarray(pixels).save(folder/name,compress_level=3)
            outputs[name]=sha(folder/name)
    record=dict(school=manifest['school'],id=cam['id'],area=cam['area'],
                environment=region(manifest['school'],cam['id']),camera=cam,signature=signature,
                input_sha256=hashes,outputs=outputs,source_measurement=source['measured'],
                godot=godot,**image,depth=depth,id_agreement=labels,groups=groups,
                materials=material,method='../../methods.json')
    save(target,record)
    return record,False


def run(args):
    sig=digest_obj([sha(Path(__file__)),sha(Path(__file__).with_name('comparison_metrics.py')),RULES])
    save(args.root/'methods.json',RULES)
    frames=[]
    for manifest in cameras_of(args.manifests):
        school=manifest['school']
        if args.schools and school not in args.schools:continue
        folder=args.root/school
        info=load(folder/'source_geometry.json')
        palette=load(folder/'id_palette.json')
        buildings=load(folder/'buildings.json')
        assert buildings['geometry_sha256']==sha(folder/'source_geometry.json')
        materials=info['materials']
        codes={name:k for k,name in enumerate(sorted({m['shader'] for m in materials}))}
        shaders=np.array([codes[item['shader']] for item in materials],dtype=np.uint8)
        index=dict(building=np.asarray(buildings['is_architecture']),building_digest=digest_obj(buildings),
                   materials=materials,shaders=shaders,codes=codes,geometry_digest=digest_obj(info),
                   palette=palette,palette_digest=digest_obj(palette))
        for cam in manifest['cameras']:
            if args.only and cam['id'] not in args.only:continue
            start=time.perf_counter()
            result,cached=compare(args.root,manifest,cam,index,sig,args.redo,args.stats_only)
            frames.append(result)
            print('CACHED' if cached else 'COMPARED',school,cam['id'],
                  round(result['ssim'],4), round(result['delta_e76_mean'],3),
                  result['id_agreement'].get('fraction'),round(time.perf_counter()-start,3),flush=True)
    if not frames:raise ValueError("No matching manifest or camera")
    return frames


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--root',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--schools',nargs='+')
    ap.add_argument('--only',nargs='+')
    ap.add_argument('--redo',action='store_true')
    ap.add_argument('--stats-only',action='store_true')
    run(ap.parse_args())

