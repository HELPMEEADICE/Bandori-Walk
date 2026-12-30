"""Rasterize selected actual architecture, not a player indoor flag. No foliage or furniture."""
from resources import *
from scipy.ndimage import maximum_filter
import ctypes as ct, subprocess,os,sys
here=Path(__file__).resolve().parent
cpp=here/'rain_raster.cpp'
lib=P/'.work'/('rain_raster.dll' if os.name=='nt' else 'rain_raster.so')
if not lib.exists() or lib.stat().st_mtime<cpp.stat().st_mtime:
    subprocess.run(['g++','-std=c++17','-O3','-shared',*(['-static'] if os.name=='nt' else ['-fPIC']),str(cpp),'-o',str(lib)],check=True)
raster=ct.CDLL(str(lib)).project
raster.argtypes=[ct.c_void_p,ct.c_int,ct.c_int,ct.c_void_p,ct.c_void_p,ct.c_void_p,ct.c_int]
raster.restype=None
categories={'hanasakigawa':'Shell Urban CoveredWalk Canopy Stairs Stair Roof Rooftop RoofAccess Exterior Entry Structure Trusses Floor Lobby Stage Envelope Path Site Garden Court Landscape Planter Water Pool Boundary Safety Glazing',
'haneoka':'Slabs Flooring Ceilings Envelope Steps Exterior Walls Partitions Roof Stairs Stages Floor Access Basin Water Passages Paving Street Sitework Surface Court Structure Gates Masonry Ceiling Facade StreetFaces Skyline Frontage Canopy Steps Windows',
'tsukinomori':'Ground Streets Environment Exteriors EntryWalls Pavilion Slabs StairTrim Stairs Structure Walls Portico Elevation RoofAccess Roofs BicycleParking Athletics Services Piers Edging Planters Windows Boundary'}
def run(k):
    d=Library(k)
    rect=np.array([-136.,-235.,272.,272.],dtype=np.float32);h=w=4096
    pic=np.full((h,w),-1000.,np.float32)
    keep=set(categories[k].split());stats=Counter()
    for r in d.records:
        if r['category'] not in keep or r['type']=='FONT' or r.get('action'):continue
        if max(np.subtract(*r['bounds'][::-1]))<.45:continue
        if r['category']=='BicycleParking' and any(p in r['id'].lower() for p in ['bike','cycle.','rack.','bicycle.']):continue
        v,t=d.arrays(r['gid']);m=tx(r['matrix'])
        points=np.ascontiguousarray(v[:,:3]@m[:3,:3].T+m[:3,3],dtype=np.float32)
        indices=np.ascontiguousarray(t[:,:3])
        raster(pic.ctypes.data,w,h,rect.ctypes.data,points.ctypes.data,indices.ctypes.data,len(indices))
        stats[r['category']]+=len(indices)
    # One texel guard at building edges. Scalar half floats are linear metres.
    out=maximum_filter(pic,size=3,mode='nearest').astype('<f2')
    path=d.dest/'rain.bw';out.tofile(path)
    m=dict(width=w,height=h,rect=rect.tolist(),source=d.meta['sha256'],format='RH',bytes=path.stat().st_size,sha256=sha(path),triangles=sum(stats.values()),category=stats,min=float(np.min(pic[pic>-999])),max=float(np.max(pic)),coverage=int((out!=-1000).sum()))
    dump(P/'reports/upstream'/(k+'_rain.json'),m)
    print(k,m['coverage'],m['min'],m['max'],m['triangles'],flush=True)
if __name__=='__main__':
    for k in [a for a in sys.argv if a in SCHOOLS] or SCHOOLS:run(k)
