"""Build supplemental occlusion from real faces, retaining openings between them."""
from resources import *
STRUCTURAL={'Slabs','Walls','Partitions','Shell','Ceilings','Roof','Roofs','Ceiling','Envelope',
            'Flooring','Structure','Elevation','Exterior','Wall','ExteriorWalls','Finishes',
            'Boundary','Perimeter','Facade','Facades','Floor'}
def bake(scene):
    groups=Counter()
    blocks=[]
    for r in scene.records:
        if scene.follow(r) or 'time_hand' in r or r['category'] not in STRUCTURAL:continue
        if any(name in scene.sets['transparent'] or name in scene.sets['leaf'] or 'water' in name.lower() for name in r['materials'] if name):continue
        # Clip nothing to bounds. A gap in the mesh must remain a gap in the occluder.
        p=scene.world_points(r)[scene.arrays(r['gid'])[1][:,:3]]
        norm=np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])
        broad=(np.einsum('ij,ij->i',norm,norm)>.36)
        if not broad.any():continue
        blocks.append(p[broad].reshape(-1,3))
        groups[r['category']]+=int(broad.sum())
    faces=np.ascontiguousarray(np.vstack(blocks),dtype='<f4')
    assert np.isfinite(faces).all() and len(faces)%3==0
    target=scene.dest/'visibility.bw'
    target.write_bytes(faces.tobytes())
    dump(P/'reports/performance'/(scene.k+'_occluders.json'),dict(triangles=len(faces)//3,bytes=target.stat().st_size,sha256=sha(target),categories=dict(groups)))
    print(scene.k,'occlusion triangles',len(faces)//3,flush=True)
if __name__=='__main__':
    for k in [a for a in sys.argv if a in SCHOOLS] or SCHOOLS:bake(Library(k))
