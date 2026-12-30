"""Pin the experiment's camera, RGB, depth and material-ID files before a review."""
import argparse
from pathlib import Path
import shutil
from datetime import datetime, timezone
from audit_references import ROOT, load, save
from source_geometry import sha


# Original object categories used for the architectural outline diagnostic.
BUILDING = frozenset("""
Canopy CoveredWalk Doors Entry Envelope Exterior Finishes Floor Glazing Lobby Roof RoofAccess
Rooftop Shell Stair Stairs Structure Trusses Ceiling Ceilings Facade Flooring Frontage Gates
Ironwork Lifts Masonry Partitions Passages RoofRailing Slabs Steps Walls Windows EntryWalls
Elevation Exteriors InteriorTrim Pavilion Piers Portico Roofs StairTrim
""".split())


def snapshot(manifests,game,destination,assets,raw):
    record=dict(utc=datetime.now(timezone.utc).isoformat(),school={})
    for path in sorted(manifests.glob('*.json')):
        manifest=load(path)
        school=manifest['school']
        dest=destination/school
        dest.mkdir(exist_ok=True,parents=True)
        library=load(assets/school/'library.json')
        assert library["source_sha256"]==manifest["sha256"]
        id_palette={name:item['id_color'] for name,item in library['materials'].items()}
        save(dest/'id_palette.json',id_palette)
        obj=load(dest/'source_geometry.json')
        members=raw/school/'members.json'
        assert sha(members)==obj['members_sha256']
        records={o['name']:o.get('category','') for o in load(members) if o.get('gid')}
        flags=[False]+[records[k] in BUILDING for k in obj['objects'][1:]]
        save(dest/'buildings.json',dict(geometry_sha256=sha(dest/'source_geometry.json'),
            categories=sorted(BUILDING),is_architecture=flags))
        entries={}
        for camera in manifest['cameras']:
            key=camera['id']
            folder=game/school/key
            target=dest/key
            target.mkdir(exist_ok=True)
            names=["godot_camera.json","godot_render.png","godot_depth.f32","godot_depth.f32.json","godot_id.png"]
            stamps={}
            for name in names:
                path=folder/name
                if name=='godot_id.png' and not path.exists() and not (target/name).exists(): continue
                stamps[name]=path.stat().st_mtime_ns
                if path.resolve()!=(target/name).resolve(): shutil.copy2(path,target/name)
            assert all((folder/n).stat().st_mtime_ns==stamps[n] for n in stamps),"Capture changed during snapshot"
            entries[key]={name:sha(target/name) for name in stamps}
        record['school'][school]=dict(sha256=manifest["sha256"],images=entries,palette=sha(dest/'id_palette.json'))
        print('SNAPSHOT',school,len(entries))
    save(destination/'snapshot.json',record)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--game',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--destination',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--assets',type=Path,default=ROOT/'assets'/'materials')
    ap.add_argument('--raw',type=Path,default=ROOT/'reports'/'raw')
    snapshot(**vars(ap.parse_args()))

