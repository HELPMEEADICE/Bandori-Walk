"""Project the evaluated unbatched Blender geometry into each reference camera.

The opaque depth here is geometric, independent of Godot draw calls, LOD, instancing,
texture sampling and presentation. Transparent panes/water carry the front material
tag but do not occlude the post-opaque depth. A light-space map estimates direct
sun visibility. It is not a Cycles shadow pass.
"""
from __future__ import annotations

import argparse
from ctypes import CDLL, c_void_p, c_int, c_size_t
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import numpy as np

from audit_references import load, save, ROOT

C=np.array([[1.,0.,0.],[0.,0.,1.],[0.,-1.,0.]])
TRANSPARENT={"glazing","water"}
ALPHA=1<<31
CONVENTION='axial metres, positive forward, 0 sky; two-sided, pixel centres, unbatched evaluated geometry'
OCCLUSION='directional solar visibility proxy. 0 unknown or transparent, 1 exposed, 2 occluded'


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()


def native(cache):
    source=Path(__file__).with_name('projection.rs')
    ext='.dll' if os.name=='nt' else '.dylib' if sys.platform=='darwin' else '.so'
    target=cache/('projection_'+sha(source)[:16]+ext)
    target.parent.mkdir(parents=True,exist_ok=True)
    if not target.exists():
        subprocess.run(['rustc','--edition=2021','--crate-type=cdylib','-C','opt-level=3',
                        '-C','panic=abort','-o',str(target),str(source)],check=True,cwd=cache)
    lib=CDLL(str(target.resolve()))
    lib.project.argtypes=[c_void_p,c_size_t,c_void_p,c_void_p,c_size_t,c_void_p,c_size_t]+[c_void_p]*5
    lib.project.restype=c_int
    return lib


def project(lib,stream,rows,matrices,slots,camera,shadow=False):
    w,h=int(camera['width']),int(camera['height'])
    parallel=camera['type']=='orthogonal'
    focal=camera['optics']['pixels_per_unit']
    cx,cy=camera['optics']['principal_px']
    lens=np.array([w,h,focal,cx,cy,camera['near'],camera['far'],int(parallel),int(shadow)],dtype='<f8')
    assert rows.shape==(len(rows),6) and matrices.shape==(len(rows),3,4)
    assert rows.dtype==np.dtype('<u8') and matrices.dtype==np.dtype('<f8')
    assert slots.dtype==np.dtype('<u4') and slots.ndim==1 and stream.dtype==np.uint8
    assert all(arr.flags.c_contiguous and arr.flags.aligned for arr in [stream,rows,matrices,slots])
    assert np.isfinite(lens).all() and np.isfinite(matrices).all()
    depth=np.full((h,w),np.inf,dtype='<f4')
    shape=(1,1) if shadow else (h,w)
    front=np.full(shape,np.inf,dtype='<f4')
    material=np.zeros(shape,dtype='<u4')
    owner=np.zeros_like(material)
    status=lib.project(stream.ctypes.data,stream.nbytes,rows.ctypes.data,matrices.ctypes.data,len(rows),
                       slots.ctypes.data,len(slots),lens.ctypes.data,depth.ctypes.data,front.ctypes.data,
                       material.ctypes.data,owner.ctypes.data)
    if status!=0:
        raise ValueError(f'Invalid raw geometry, projection error {status}')
    depth[~np.isfinite(depth)]=0.
    front[~np.isfinite(front)]=0.
    return dict(depth=depth,front=front,material=material,owner=owner)


def world_to_camera(cam):
    # The serialized basis is an array of world-space column vectors, interpreted as
    # rows here for the inverse. Change sign on Y and Z to get right/down/forward.
    return np.diag([1.,-1.,-1.])@np.asarray(cam['basis'])


def unit(x):
    return x/np.linalg.norm(x)


class MeshSource:
    def __init__(self,lib,root,assets,manifest):
        self.lib=lib
        self.manifest=manifest
        self.school=school=manifest['school']
        raw=root/'reports'/'raw'/school
        geo=load(raw/'geometry.json')
        objects=[o for o in load(raw/'members.json') if o.get("gid")]
        material_library=assets/school/'library.json'
        catalog=load(material_library)
        assert catalog['source_sha256']==manifest['sha256']==load(raw/'master.json')['sha256']
        mats=catalog["materials"]
        material_ids={name:i+1 for i,name in enumerate(sorted(mats))}
        self.materials=[dict(name='',shader='sky')]+[dict(name=n,shader=mats[n]['shader']) for n in sorted(mats)]
        self.owners=['']+[o['name'] for o in objects]
        self.shaders=np.array([m['shader'] for m in self.materials])
        self.transparent=np.isin(self.shaders,list(TRANSPARENT))
        rows=[]
        slots=[]
        for i,o in enumerate(objects):
            m=geo[o['gid']]
            rows.append((m['offset'],m['v'],m['t'],len(slots),len(o['materials']),i+1))
            assert all(0<=j<len(o['materials']) for j in m['used'])
            slots.extend(material_ids[n] | (ALPHA if self.transparent[material_ids[n]] else 0) for n in o['materials'])
        self.rows=np.array(rows,dtype='<u8')
        self.slots=np.array(slots,dtype='<u4')
        original=np.asarray([o['matrix'] for o in objects])
        self.rotation=C@original[:,:,:3]@C.T
        self.position=original[:,:,3]@C.T
        b=np.asarray([geo[o['gid']]['aabb'] for o in objects])
        self.extent=np.maximum(0.,.5*(b[:,1]-b[:,0]))
        self.centres=b.mean(axis=1)
        path=root/'.work'/school/'geometry.bin'
        self.info=dict(school=school,source_sha256=manifest['sha256'],method=CONVENTION,
                       visibility=OCCLUSION,materials=self.materials,objects=self.owners,
                       geometry_bytes=path.stat().st_size,mesh_index_sha256=sha(raw/'geometry.json'),
                       members_sha256=sha(raw/'members.json'),material_library_sha256=sha(material_library),
                       rasterizer_sha256=sha(Path(__file__).with_name('projection.rs')),
                       script_sha256=sha(Path(__file__)),transparent_shaders=sorted(TRANSPARENT))
        self.stream=np.memmap(path,mode='r',dtype='u1')
        self.visible=0

    def render(self,cam,shadow=False):
        rotation=world_to_camera(cam)
        basis=rotation@self.rotation
        offset=(self.position-np.asarray(cam['origin']))@rotation.T
        extent=np.einsum('ijk,ik->ij',np.abs(basis),self.extent)+.00001
        centre=offset+np.einsum('ijk,ik->ij',basis,self.centres)
        lo=centre-extent
        hi=centre+extent
        keep=(hi[:,2]>=cam['near'])&(lo[:,2]<=cam['far'])
        cx,cy=cam['optics']['principal_px']
        scale=cam['optics']['pixels_per_unit']
        if cam['type']=='orthogonal':
            z0=z1=1./scale
        else:
            z0=np.maximum(lo[:,2],cam['near'])/scale
            z1=np.minimum(hi[:,2],cam['far'])/scale
        for axis,base,size in [(0,cx,cam['width']),(1,cy,cam['height'])]:
            keep&=(hi[:,axis]>=np.minimum(-base*z0,-base*z1))
            keep&=(lo[:,axis]<=np.maximum((size-base)*z0,(size-base)*z1))
        matrices=np.concatenate((basis[keep],offset[keep,:,None]),axis=2)
        self.visible=int(keep.sum())
        return project(self.lib,self.stream,self.rows[keep],np.ascontiguousarray(matrices),self.slots,cam,shadow)

    def solar_map(self,resolution=4096):
        sun=unit(np.asarray(self.manifest['sun_direction']))
        centres=self.position+np.einsum('ijk,ik->ij',self.rotation,self.centres)
        centre=np.median(centres,axis=0)
        centre[1]=8.
        right=unit(np.cross([0.,1.,0.],sun))
        axis=unit(np.cross(sun,right))
        span=300.
        self.sun=dict(type='orthogonal',origin=centre+sun*1000.,basis=np.vstack((right,axis,sun)),
                      width=resolution,height=resolution,near=1.,far=1900.,
                      optics=dict(principal_px=[.5*resolution]*2,pixels_per_unit=resolution/span))
        self.sun_map=self.render(self.sun,True)['depth']
        self.info['daylight']=dict(direction=sun.tolist(),centre=centre.tolist(),span_m=span,
                                   resolution=resolution,cell_size_m=span/resolution,bias_m=.19)

    def estimate_sun(self,camera,frame):
        opaque=(frame['depth']>0.)&~self.transparent[frame['material']]
        result=np.zeros_like(frame['depth'],dtype=np.uint8)
        yy,xx=np.nonzero(opaque)
        z=frame['depth'][yy,xx].astype(np.float64)
        cx,cy=camera['optics']['principal_px']
        pitch=1./camera['optics']['pixels_per_unit']
        scale=pitch if camera['type']=='orthogonal' else pitch*z
        points=np.vstack(((xx+.5-cx)*scale,(yy+.5-cy)*scale,z))
        rotation=world_to_camera(self.sun)
        projected=(rotation@world_to_camera(camera).T)@points
        projected+=(rotation@(np.asarray(camera['origin'])-self.sun['origin']))[:,None]
        x,y=np.floor(projected[:2]*self.sun['optics']['pixels_per_unit']+.5*self.sun['width']).astype(np.int32)
        mask=(x>=0)&(y>=0)&(x<self.sun['width'])&(y<self.sun['height'])
        depth=self.sun_map[y[mask],x[mask]]
        result[yy[mask],xx[mask]]=np.where(depth<=0,0,np.where(projected[2,mask]>depth+.19,2,1))
        return result


def digest_obj(value):
    return hashlib.sha256(json.dumps(value,sort_keys=True,ensure_ascii=False).encode()).hexdigest()


def run(source,manifest,destination,args):
    folder=destination/manifest['school']
    folder.mkdir(exist_ok=True,parents=True)
    start=time.perf_counter()
    source.solar_map(args.shadow_size)
    save(folder/'source_geometry.json',source.info)
    signature=digest_obj(source.info)
    print('SOLAR',manifest['school'],source.visible,round(time.perf_counter()-start,2),flush=True)
    for cam in manifest['cameras']:
        if args.only and cam['id'] not in args.only:
            continue
        if (ROOT/'.pause_reference').exists():
            print("GEOMETRY_PAUSED",flush=True)
            return False
        start=time.perf_counter()
        frame_dir=folder/cam['id']
        frame_dir.mkdir(exist_ok=True)
        path=frame_dir/'reference_geometry.npz'
        summary=frame_dir/'geometry.json'
        token=digest_obj([cam,signature])
        if not args.redo and path.is_file() and summary.is_file():
            old=load(summary)
            if token==old.get('signature') and old.get('sha256')==sha(path):
                print('GEOMETRY_CACHED',manifest['school'],cam['id'],flush=True)
                continue
        frame=source.render(cam)
        frame['sun']=source.estimate_sun(cam,frame)
        front=frame['material']
        classes=np.bincount(front.ravel(),minlength=len(source.materials))
        groups={str(k):int(classes[source.shaders==k].sum()) for k in np.unique(source.shaders)}
        assert max(frame['owner'].max(),len(source.owners)-1)<65536 and len(source.materials)<65536
        frame['owner']=frame['owner'].astype(np.uint16)
        frame['material']=front.astype(np.uint16)
        with path.open('wb') as output:
            np.savez_compressed(output,**frame)
        elapsed=round(time.perf_counter()-start,3)
        save(summary,dict(id=cam['id'],signature=token,sha256=sha(path),culled_to=source.visible,
                          seconds=elapsed,method=CONVENTION,front_pixels=groups,
                          geometry_pixels=int(np.count_nonzero(frame['depth'])),sun_pixels=np.bincount(
                              frame['sun'].ravel(),minlength=3).tolist()))
        print('GEOMETRY',manifest['school'],cam['id'],source.visible,elapsed,groups,flush=True)
    return True


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--root',type=Path,default=ROOT,help='Folder containing reports/raw and .work')
    ap.add_argument('--assets',type=Path,help='Folder containing <school>/library.json')
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--out',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--cache',type=Path,default=ROOT/'.work'/'geometry_check')
    ap.add_argument('--schools',nargs='+')
    ap.add_argument('--only',nargs='+')
    ap.add_argument('--redo',action='store_true')
    ap.add_argument('--shadow-size',type=int,default=4096)
    args=ap.parse_args()
    if args.assets is None:
        args.assets=args.root/'assets'/'materials'
    lib=native(args.cache.resolve())
    for path in sorted(args.manifests.glob('*.json')):
        manifest=load(path)
        if args.schools and manifest["school"] not in args.schools: continue
        source=MeshSource(lib,args.root,args.assets,manifest)
        if not run(source,manifest,args.out,args):
            break
        del source


if __name__=='__main__':
    main()

