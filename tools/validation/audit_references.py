"""Check PNG headers, image hashes, actual Blender projection, and source provenance.

No render is modified. --sync-metadata only adds computed optics and updates reviewed
location captions when all previous camera and capture measurements still agree.
"""
import argparse
from pathlib import Path
import hashlib
import json
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]


def load(path):
    return json.loads(path.read_text(encoding='utf-8'))


def save(path, obj):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(json.dumps(obj,ensure_ascii=False,indent=2,allow_nan=False)+'\n',encoding='utf-8')


def check_reference(root, manifest, camera):
    directory=root/manifest['school']/camera['id']
    image=directory/'blender_reference.png'
    meta=load(directory/'blender.json')
    assert hashlib.sha256(image.read_bytes()).hexdigest()==meta['sha256'], image
    with Image.open(image) as im:
        assert im.format=="PNG" and im.size==(camera['width'],camera['height']) and im.mode=='RGB',image
        im.verify()
    profile=meta['profile']
    assert profile['source_sha256']==manifest['sha256'] and profile['time']==camera['hour']
    assert profile['weather']==camera['weather'] and not profile['crop'] and not profile['render_border']
    assert profile['image_size']==[camera['width'],camera['height']]
    original = dict(meta['camera'])
    original['area']=camera['area']
    assert abs(original['fov']-camera['fov'])<1.e-12, directory
    original['fov']=camera['fov']
    original.setdefault('optics',camera.get('optics'))
    assert original==camera, (directory,'unexpected camera change')
    proof=meta['measured']
    assert proof['origin_delta_m']<.00006 and proof['basis_delta']<.00001
    assert abs(proof['vertical_fov']-camera['fov'])<.00005
    assert max(map(abs,proof['principal_ndc']))<1.e-5
    return meta


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--references',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--out',type=Path,default=ROOT/'reports'/'reference_audit.json')
    ap.add_argument('--sync-metadata',action='store_true')
    args=ap.parse_args()
    report=dict(schools={}, count=0)
    for path in sorted(args.manifests.glob('*.json')):
        manifest=load(path)
        school=manifest['school']
        poses=set()
        rows=[]
        hashes=set()
        for camera in manifest['cameras']:
            meta=check_reference(args.references,manifest,camera)
            if args.sync_metadata and camera!=meta["camera"]:
                meta['camera']=camera
                save(args.references/school/camera['id']/'blender.json',meta)
            key=tuple((round(x,5) for x in camera["origin"]+camera["basis"][2]+[camera['fov']]))
            assert key not in poses and meta['sha256'] not in hashes, camera['id']
            poses.add(key)
            hashes.add(meta['sha256'])
            rows.append(dict(id=camera['id'],camera=camera['camera'],area=camera['area'],
                             sha256=meta['sha256'],seconds=meta['seconds'],**meta['measured']))
        assert len(rows)>=30
        report['schools'][school]=dict(count=len(rows),time=manifest['hour'],weather=manifest['weather'],
             version=manifest['version'],source_sha256=manifest['sha256'],
             max_fov_delta_deg=max(r['fov_delta_degrees'] for r in rows),
             max_origin_delta_m=max(r['origin_delta_m'] for r in rows),
             max_basis_delta=max(r['basis_delta'] for r in rows),frames=rows)
        report['count']+=len(rows)
        print(school,len(rows),report['schools'][school]['max_fov_delta_deg'])
    assert len(report['schools'])==3 and report['count']>=90
    save(args.out,report)


if __name__=="__main__":
    main()

