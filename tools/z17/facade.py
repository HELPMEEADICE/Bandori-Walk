"""Trim inspected opaque joints in the backing mesh's own coordinates."""
import json
from pathlib import Path
import numpy as np
from joints import Joints
from repair import cut

P = "__palette__"
JOBS = {
    "haneoka": [
        *(( (i,1,P), (i,2,"Oak"), 1, y) for i in (9499,9500) for y in (2.547,4.41)),
        ((9373,0,"Plank"), (9444,0,P), 2,-134),
        ((9380,0,"Plank"), (9499,1,P), 0,-90.7),
        ((9381,0,"Plank"), (9500,1,P), 0,-51.7),
        ((7694,0,"AquaFloor"), (7706,2,"Mosaic"), 1,.36),
        ((7694,0,"AquaFloor"), (7706,1,P), 1,.36),
        ((9422,2,"GymFloor"), (9479,1,P), 1,1.44),
        ((9252,4,"Wall"), (9089,2,"GymFloor"), 1,2.34),
        ((2656,1,"Concrete"), (8731,0,"Wall"), 0,-13.35),
        ((4803,1,"Concrete"), (8731,0,"Wall"), 0,16.02),
        *(((i,0,"Ceiling"), (i+2,0,"Wall"), 0,-13.59)
          for i in (2579,2920,3405,3881,4368)),
    ],
    "tsukinomori": [
        ((8074,1,"HallBrick"), (7985,2,"Ashlar"), 2,-57.6),
        ((6926,4,"Limestone"), (7470,0,"Pearl"), 0,20),
        ((1767,2,"Pearl"), (1764,2,P), 1,3.98),
        *(((i,0,P), (i,2,"Ashlar"), 1,1.84) for i in (602,603)),
    ],
    "hanasakigawa": [
        ((3970,0,"Plaster"), (4043,0,P), 1,1.043),
        ((4669,0,"Wall"), (4731,0,P), 1,.36),
        *(((i,0,"Wall"), (j,2,"Hall / Acoustic tile"), 1,y)
          for i,j,y in [(9146,9259,3.36),(9593,9715,6.96),
                        (10049,10171,10.56),(10572,10694,14.16)]),
    ],
}


def transform(row):
    name, values = row
    assert not name
    xf = np.array(values).reshape(3,4)
    assert np.allclose(xf[:,:3].T @ xf[:,:3], np.eye(3), atol=1e-6)
    return xf[:,:3], xf[:,3]


def trim(scene, draws, dst, src, axis, height):
    target = scene.surface(*dst)
    owner = scene.surface(*src, mask=True)
    assert not (owner[0] & 6 or target[0] & 6)
    basis, offset = transform(draws[dst[0]][4][0])
    local_axis = abs(basis[axis]).argmax()
    assert abs(basis[axis,local_axis]) > .999999
    plane = (height-offset[axis])/basis[axis,local_axis]
    coords = target[1][0][:,local_axis]
    values = np.unique(coords[abs(coords-plane)<.00002])
    assert len(values)==1, (dst, plane, values)
    # Intersect coverage across all LODs, combining permanent instances per level.
    verts = []
    levels = [[] for _ in owner[2]]
    for row in draws[src[0]][4]:
        b, t = transform(row)
        world = owner[1][0] @ b.T + t
        on = abs(world[:,axis]-height) < .00002
        local = (world-offset) @ np.linalg.inv(basis).T
        local[on,local_axis] = values[0]
        for group, (_, ix) in zip(levels,owner[2]):
            group.append(ix[on[ix].all(axis=1)] + len(verts)*len(local))
        verts.append(local)
    mask = [0,[np.vstack(verts)],[(0,np.vstack(group)) for group in levels]]
    changes = cut(target, mask, np.zeros(3))
    if changes:
        clean(target)
    return changes


PANELS = {8622,8624,8625,8626,8818,8820,8821,8822,9084,9085,9087,9088,
          9090,9092,9182,9184,9185,9188}


def clean(surface):
    # Rounding to the stream's float32 can collapse very narrow remnants.
    surface[0] &= ~8
    for i,(dist,ix) in enumerate(surface[2]):
        v = surface[1][0][ix].astype(float)
        area = np.linalg.norm(np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0]),axis=1)*.5
        keep = area >= 1.e-10
        assert keep.any()
        surface[2][i] = dist,ix[keep]


def panels(scene):
    # Only within a mesh. Both layers always share the same page and transform.
    names = json.loads(Path('.work/z17/tsukinomori.json').read_bytes())[1]
    found = set()
    changes = []
    for page in scene.manifest['pages']:
        rows = page['rows']
        for mid in sorted({g[0] for j,g in rows if j in PANELS}):
            users = [(j,g) for j,g in rows if g[0]==mid]
            for j,g in users:
                assert j in PANELS and [names[k][0] for k in g[1][:2]] in (
                    ['Maple','Cedar'],['Mosaic',P])
                found.add(j)
            mesh = scene.page_mesh(page['path'],mid)
            assert not ((mesh[1][0] | mesh[0][0]) & 6)
            audit = cut(mesh[1],mesh[0],np.zeros(3))
            assert audit
            clean(mesh[1])
            changes.append([users[0][0],1,audit])
    assert found == PANELS
    return changes


if __name__ == "__main__":
    report = {}
    for school, jobs in JOBS.items():
        scene = Joints(school)
        draws = dict(scene.manifest["draws"])
        report[school] = []
        for job in jobs:
            changes = trim(scene,draws,*job)
            assert changes, job
            report[school].append([*job,changes])
        if school == 'tsukinomori':
            Path("reports/z17/panels.json").write_text(json.dumps(panels(scene)))
        scene.save()
    Path("reports/z17/facade.json").write_text(json.dumps(report,indent=1))
