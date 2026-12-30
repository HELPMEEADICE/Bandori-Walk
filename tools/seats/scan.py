"""Rebuild in project root after the read-only Blender transform audit."""
import collections,json,re,sys
from pathlib import Path
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'importer'))
from resources import Library,SCHOOLS,tx,point,dump
base=Path('tools/seats')
overrides=json.loads((base/'exceptions.json').read_bytes())
def extract(lib,r):
    name=r['data']
    v,t=lib.arrays(r['gid'])
    p=v[:,:3].astype(float)
    mat=tx(r['matrix'])
    floor=0. if name=='Astro.Cushion' else p[:,1].min()
    pan='Auditorium.Pan' in name
    if pan:
        floor=-.414
        if r['action']['rest']=='up':
            a=np.radians(-68)
            p[:,1:]=p[:,1:]@np.array([[np.cos(a),np.sin(a)],[-np.sin(a),np.cos(a)]])
    a,b,c=p[t[:,:3]].transpose(1,0,2)
    normal=np.cross(b-a,c-a)
    area=np.abs(normal[:,1])*.5
    mid=(a+b+c)/3
    y=mid[:,1]-floor
    mask=(area>.41*np.linalg.norm(normal,axis=1))&(y>.28)&(y<.56)
    if area[mask].sum()<.038:return
    h=np.bincount(np.rint(y[mask]*100).astype(int),weights=area[mask])
    good=np.where(h>max(.009,h.max()*.22))[0]
    if not len(good):return
    level=good[-1]*.01
    sel=mask&(abs(y-level)<.019)
    plane=p[t[sel,:3].ravel()]
    lo,hi=plane.min(0),plane.max(0)
    center=(lo+hi)/2
    center[1]=np.average(mid[sel,1],weights=area[sel])
    back=p[p[:,1]>floor+.70]
    offset=back.mean(0)-center if len(back) else np.zeros(3)
    offset[1]=0
    axis=int(abs(offset).argmax()) if np.linalg.norm(offset)>.066 else (2 if hi[0]-lo[0]>hi[2]-lo[2] else 0)
    if pan:axis=2
    if hi[0]-lo[0]>1.55*(hi[2]-lo[2]):axis=2
    elif hi[2]-lo[2]>1.55*(hi[0]-lo[0]):axis=0
    face=np.eye(3)[axis]*(-1 if pan or offset[axis]>=0 else 1)
    side=np.cross(face,[0,1,0])
    span=np.ptp(plane@side)
    depth=np.ptp(plane@face)
    if depth<.14 or span<.2:
        plane=p[t[mask,:3].ravel()]
        span=np.ptp(plane@side)
        depth=np.ptp(plane@face)
        center[[0,2]]=((plane.min(0)+plane.max(0))/2)[[0,2]]
    if name in ('Field.Sport.Court.Bench','Tennis.Sport.Tennis.Benches'):
        out=[]
        for origin,size,angles,_ in r['boxes']:
            if size[1]>.5 or size[0]<1.4:continue
            theta=np.radians(angles[2])
            right=np.array([np.cos(theta),0,-np.sin(theta)])
            face=np.cross([0,1,0],right)
            at=np.array([origin[0],0.,-origin[1]])
            d=p-at
            region=(abs(d@right)<size[0]*.51)&(abs(d@face)<.32)
            high=d[region&(p[:,1]>.64)]
            if len(high) and high.mean(0)@face>0:face=-face
            support=plane[region[t[sel,:3].ravel()]]
            if len(support)<3:support=p[region&(p[:,1]>.38)&(p[:,1]<.46)]
            if not len(support):continue
            extent=support@right
            front=support@face
            width=np.ptp(extent)
            n=max(1,int((width+.075)/.51))
            for j in range(n):
                q=right*(extent.min()+(j+.5)*width/n)+face*(front.max()+front.min())*.5
                q[1]=np.median(support[:,1])
                out.append(dict(id=r['id']+'@'+str(len(out)+1),source=r['id'],room=str(r['room_id']),p=point(mat[:3,:3]@q+mat[:3,3],4),height=round(float(q[1]),4),f=point(mat[:3,:3]@face,5),width=round(float(width/n),3),depth=round(float(np.ptp(front)),3),back=.20 if len(high) else 0.,tilt=0,kind='bench',sound='metal',origin=point(mat[:3,3],7),pan='',reversible=not len(high)))
        return out
    if re.search('OctagonalSeat|TreeBench|Quad.Seat|shade.ring',name):
        # Sample the outside edge of the actual annulus, excluding the planted core.
        xy=plane[:,[0,2]]
        radius=np.linalg.norm(xy,axis=1)
        scale=np.linalg.norm(mat[:3,0])
        radial_depth=.549 if 'TreeBench' in name else .41 if 'Quad.Seat' in name else .49
        arc=2*np.pi*(radius.max()-radial_depth*.5)*scale
        sections=4 if 'ring' in name else 8 if 'Octagonal' in name else max(8,int(arc/.555))
        out=[]
        for j in range(sections):
            angle=j*2*np.pi/sections
            normal=np.array([np.sin(angle),0.,np.cos(angle)])
            tangent=np.cross(normal,[0,1,0])
            limit=(plane@normal).max()
            if sections==4 or 'Octagonal' in name:
                step=2 if sections==8 else 5
                length=limit*2*np.tan(np.pi/sections)-.44 if sections==4 else 1.06
            else:step=1;length=arc/sections
            for n in range(step):
                q=normal*(limit-radial_depth*.5)+tangent*((n+.5-step/2)*length/step)
                q[1]=center[1]
                out.append(dict(id=r['id']+'@'+str(len(out)+1),source=r['id'],room=str(r['room_id']),p=point(mat[:3,:3]@q+mat[:3,3],4),height=round(float(q[1]-floor),4),f=point(mat[:3,:3]@normal/scale,5),width=round(float(length/step),3),depth=round(float(radial_depth*scale),3),back=0,tilt=0,kind='bench',sound='wood',origin=point(mat[:3,3],7),pan=''))
        return out
    if depth>1.1 or span<.19 or depth<.13:return
    sofa=bool(re.search('sofa|lounge|armchair|cushion|settee',name,re.I))
    count=max(1,int((span+.075)/(.61 if sofa else .51))) if span>.95 else 1
    n=re.search(r'HallSeatBlock_(\d)|Admin.Sofa.(\d)',name)
    if n:count=int(n[1] or n[2])
    block=name.startswith('HallSeatBlock')
    if block:
        # Measure the deployed upper face about the as-built side axle.
        axle=np.array([0,.376,.047])
        angle=np.deg2rad(69)
        rot=np.array([[1,0,0],[0,np.cos(angle),-np.sin(angle)],[0,np.sin(angle),np.cos(angle)]])
        plate=p[(p[:,1]>.33)&(p[:,1]<.75)&(p[:,2]>-.057)&(abs(p[:,0]-(count-1)*.304)<.235)]
        deployed=(plate-axle)@rot.T+axle
        center=np.array([0,deployed[:,1].max(),(deployed[:,2].max()+deployed[:,2].min())*.5])
        span=.608*count
        depth=.411
        floor=0.
    if 'MediaSeats' in name:count=3
    if 'Astro.Cushion' in name:count=1
    movable=name.startswith(('Class.chair','Student.Chair','INT.R1.Seat.'))
    kind='desk' if movable else 'chair' if pan else 'sofa' if sofa else 'bench' if count>1 else 'stool' if not len(back) else 'chair'
    sound='cloth' if sofa or 'Theatre' in name else 'wood' if re.search('wood|oak|maple|cedar|walnut|ply|meranti',' '.join(r['materials'])+name,re.I) else 'metal' if re.search('steel|iron|metal|fold',' '.join(r['materials'])+name,re.I) else 'plastic'
    def world(q):return mat[:3,:3]@q+mat[:3,3]
    forward=mat[:3,:3]@face
    if abs(forward[1])>.15:return
    pitch=0.
    if len(back) and np.ptp(back[:,1])>.06:
        pitch=np.degrees(np.arctan(np.polyfit(back[:,1],back@-face,1)[0]))
    out=[]
    for i in range(count):
        pos=center+side*((i+.5-count*.5)*span/count)
        q=world(pos)
        out.append(dict(id=r['id']+'@'+str(i+1),source='C2-A.Sofa.Plinth' if name=='Astro.Cushion' else r['id'],room=str(r['room_id']),p=point(q,4),height=round(float(q[1]-world([0,floor,0])[1]),4),f=point(forward,5),width=round(float(span/count),3),depth=round(float(depth),3),back=round(float(-offset@face),3),tilt=round(float(np.clip(pitch,-20,30)),1),kind=kind,sound=sound,origin=point(mat[:3,3],7),pan=r.get('action',{}).get('rest','') if pan else ''))
    for j,row in enumerate(out):
        if block:
            row['panel']=round(((count-1)*.5-j)*.608,4)
            row['kind']='chair'
            row['tilt']=7.
            row['back']=.30
            row['width']=.466
        row['loose']=movable or name.startswith(('SP.Chair.','Student.Chair','A.deskchair','INT.R1.Chair.','P.pcseat','W.F.seat.deskchair','Club.PressSeat','MS.Swivel','A.exec','Aux.Chair','SP.Stool','INT.R1.Stool','Club.C.Chair'))
        if name.startswith(('Class.chair','Student.Chair','INT.R1.Seat')):row['sound']='wood'
        row['reversible']=not pan and (len(back)==0 or (kind=='bench' and abs(row['back'])<.07))
        row['hall']='Theatre' in name or pan or block
        # Raised lateral pads, measured relative to the sitting surface.
        delta=p-pos
        d=delta@side
        arm=(delta[:,1]>.11)&(delta[:,1]<.32)&(np.abs(delta@face)<.12)
        pads=[]
        for sign in [-1,1]:
            samples=delta[arm&(sign*d>.19)&(sign*d<.39)]
            if len(samples):pads.append(point(mat[:3,:3]@samples.mean(0),4))
        if len(pads)==2:row['arms']=pads
    return out
for k in SCHOOLS:
    lib=Library(k)
    checked=json.loads((lib.work/'seat_check.json').read_bytes())
    rows=[]
    misses=[]
    for r in lib.records:
        name=r['data']
        opt=overrides.get(k,{}).get(r['id'],{})
        if opt.get('skip'):continue
        if not opt and not re.search(r'chair|bench|seat|sofa|stool|couch|ottoman|settee|TSM.Lounge|A.lounge|P.cinema|MS.Swivel|Astro.Cushion|Auditorium.Pan|^A\.(teal|exec|guest)\.',name,re.I):continue
        if re.search(r'ChairDolly|ChairTruck|Chart|ZoneInlay|BenchPack|WindowBench|Sofa.Plinth|RepairBench|Workbench|Wash.Seat|^JP\.|WindowSeat\.(?!Seat)|shade.bed|Books|RolledCharts',name,re.I):continue
        result=opt.get('rows') or extract(lib,r)
        if not result:
            misses.append([r['id'],name])
            continue
        assert checked.get(r['id'],10)<.001,r['id']
        for seat in result:
            if 'spans' in opt:
                index=seat['id'].rsplit('@',1)[1]
                if index not in opt['spans']:continue
                local,width=opt['spans'][index]
                transform=tx(r['matrix'])
                pos=np.array(seat['p'])
                axis=transform[:3,0]
                seat['p']=point(pos+axis*(local-(pos-transform[:3,3])@axis),4)
                seat['width']=width
            if 'surface_y' in opt:
                height=round(opt['surface_y']+tx(r['matrix'])[1,3],4)
                seat['height']=round(height-seat['p'][1]+seat['height'],4)
                seat['p'][1]=height
            rows.append(seat)
    assert len(rows)==len(set(x['id'] for x in rows))
    dump(lib.dest/'seats.bw',rows,None)
    dump(Path('reports/seats')/(k+'_review.json'),misses)
    print(k,len(rows),collections.Counter(x['kind'] for x in rows),len(misses),collections.Counter(x[1] for x in misses).most_common(10))
