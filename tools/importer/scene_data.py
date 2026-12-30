"""Reconstruct rigid transforms in the same coordinate frame as the runtime meshes.
Structural metadata comes from live local_proxy properties, never hidden collision snapshots.
"""
from resources import *
from stairs import add_flights
from scipy.spatial.transform import Rotation
import re, zlib,time
from functools import lru_cache
@lru_cache(5000)
def rotation(r):
    return C@Rotation.from_euler('xyz',r,degrees=True).as_matrix()@C.T
def box_data(parent,box):
    c,s,rot,kind=box
    m=np.eye(4);m[:3,3]=xyz(c);m[:3,:3]=rotation(tuple(rot))
    m=parent@m
    l=np.linalg.norm(m[:3,:3],axis=0)
    m[:3,:3]/=l
    if abs(np.linalg.det(m[:3,:3])-1)>1.e-4:raise ValueError((kind,m.tolist()))
    size=np.maximum(.0015,np.abs(xyz(s))*l)
    return [flat(m),point(size),kind]
def motion_kind(k,r):
    a=r.get('action',{});role=a.get('interaction_type',a.get('role',''))
    if a.get('mode') in ('switch','toggle'):return 'light'
    if k=='hanasakigawa':
        if a.get('mode')=='fold' or r['category']=='Boundary':return 'gate'
        cat=r['category']
        if cat in ('Doors','Sanitary','Envelope'):return 'door'
        if cat=='Glazing':return 'window'
        if cat in ('Curtains','Shell') or 'retract_anchor' in a:return 'curtain'
        if cat=='Storage' or cat=='Footwear':return 'cabinet'
        if any(t in r['id'].lower() for t in ['drawer','pullout']):return 'drawer'
        if any(t in r['id'].lower() for t in ['cabinet','leaf','locker']):return 'cabinet'
    if role in ('door','gate','window','light','lift','lift_door','drawer','curtain','cabinet'):return role
    if role in ('cubicle','privacy'):return 'cubicle'
    if role=='service_gate':return 'gate'
    if 'curtain' in role:return 'curtain'
    if 'drawer' in role or 'drawer' in r['name'].lower():return 'drawer'
    if 'locker' in role or role in ('glazed_bookcase','cabinet') or any(x in r['name'].lower() for x in ['.leaf.', '.door.', 'cabinet', 'locker']):return 'cabinet'
    return 'other'
def action_group(k,r,kind):
    a=r['action'];name=r['id']
    if kind=='light':return lamp_group(k,r)
    if k=='haneoka':
        return a.get('owner',a.get('linked_set',name))
    if k=='tsukinomori' and kind in ('door','gate','window','curtain'):
        return a.get('group',name)
    if k=='hanasakigawa':
        if a['mode']=='fold':return 'Gate.Main.Fold'
        # Each gym/pool panel is independent in generation/gym_parts.py.
        if kind=='door' and ('.SlidingLeaf_' in name or '.SwingLeaf_' in name):return name
        if ('Slide.Entrance' in name or 'Slide.Exit' in name) and kind=='door':
            index=int(name.split('~')[-1]) if '~' in name else 0
            return name.split('~')[0]+'.pair'+str(index//2)
    return name
def motion(r,k,kind):
    a=r['action'];mode=a['mode'];travel=float(a.get('travel',0))
    opens=a.get('rest')=='open' or a.get('state0')=='open'
    if k=='hanasakigawa':opens=a.get('default')==1
    if k=='hanasakigawa' and '.SlidingLeaf_' in r['id'] and kind=='door':
        # The generator uses default=0 for travel from the OPEN saved pose towards the jamb.
        opens=True
    initial=1.0 if opens else 0.0
    axis=a.get('axis','Z') or 'Z'
    unit=point(xyz(np.eye(3)['XYZ'.index(axis)]))
    start,end=(travel,0.) if opens else (0.,travel)
    if 'closed_delta' in a:
        start=float(a['closed_delta']);end=travel
        initial=max(0,min(1,-start/(end-start))) if abs(end-start)>1.e-8 else 0
    if mode in ['switch','toggle']:
        return 1.,{'mode':'light'}
    if mode=='fold':
        return initial,{**a,'mode':'fold'}
    data={'mode':mode,'axis':unit,'closed':start,'open':end}
    if 'retract_anchor'in a:
        data.update(mode='retract',anchor=a['retract_anchor'],span=a['retract_span'])
    return initial,data
def part_id(r):return r['name']
def is_outdoor(r):
    if str(r['building_id']) in ['Court','Field','Site','Gate','Tennis','City','Garden','Cycles','Perimeter','Street','Entry','Bridge']:return True
    return any(token in r['id'].lower() for token in ['portico','streetlight','floodlight','outdoor','facade','pathlight','polelight','exterior.'])
def axis_stats(boxes):
    if not boxes:return None
    bounds=[]
    for row,size,kind in boxes:
        m=np.reshape(row,(3,4));a=m[:,3];b=np.abs(m[:,:3])@np.array(size)*.5
        bounds+= [a-b,a+b]
    return [point(np.min(bounds,0)),point(np.max(bounds,0))]
class Stage(Library):
    def prepare(self):
        self.static=[];self.ids=[];self.rooms=[];self.names=[];self.regions={};self.lamps=[];self.switches=[]
        self.coordinated=defaultdict(list);self.groups={};self.inventory=[];self.support=[];self.occluders=[];self.warnings=[];self.clocks=[]
        self.actuated={}
        for r in self.objects:
            if r.get('lamp') and r['lamp']['kind']!='SUN':
                d=r['lamp']
                self.lamps.append(dict(id=r['id'],pos=point(tx(r['matrix'])[:3,3]),group=lamp_group(self.k,r),building=str(r['building_id']),room=str(r['room_id']),outdoor=is_outdoor(r),color=d['color'],base=d['base'],energy=d['energy'],kind=d['kind'],size=d['size'],axis=point(-tx(r['matrix'])[:3,1])))
            if 'time_hand' in r:self.clocks.append([r['name'],r['time_hand'],flat(tx(r['matrix']))])
        self.circuits=Counter(l['group'] for l in self.lamps)
        for r in self.records:
            if r['name'] in self.lift_set:continue
            if not r.get('boxes') and not r.get('action'):
                if r.get('parent') and self.by_name[r['parent']].get('action'):
                    self.coordinated[r['parent']].append([r['name'],flat(np.linalg.inv(tx(self.by_name[r['parent']]['matrix']))@tx(r['matrix']))])
                continue
            pose=tx(r['matrix'])
            if r.get('action'):
                self.register(r,pose)
            else:
                self.fixed(r,pose)
        for r in self.records:
            if self.k=='hanasakigawa' and ('Wainscot' in r['name'] or 'DoorSwitch' in r['name'] or 'Entrance.Switches' in r['name']):
                self.wall_switches(r)
        for key,parts in self.groups.items():
            for piece in parts['parts']:
                if piece['name'] in self.coordinated:piece['children']=self.coordinated[piece['name']]
            if len({round(x['initial'],3) for x in parts['parts']})>1:self.warnings.append(['mixed start',key])
        for a in self.objects:
            if a.get('action') and (a['type']=='LIGHT' or a['name'] in self.lift_set):
                kind=motion_kind(self.k,a)
                self.record(a,kind,action_group(self.k,a,kind),a['action'].get('default',0),'driver')
        for btn in self.lifts.get('buttons',[]):
            self.inventory.append(dict(id=btn['id'],school=self.k,building=btn['building'],floor=btn['floor'],room='Lift',type='button.'+btn['kind'],initial=0,controls=btn.get('cars',[btn.get('owner')]),status='TESTING',issues=[]))
    def room_index(self,r):
        b=region(r)
        if b not in self.regions:
            self.regions[b]=len(self.rooms)
            self.rooms.append(list(b))
        return self.regions[b]
    def fixed(self,r,pose):
        idx=self.room_index(r);cat=r['category']
        for b in r['boxes']:
            box=box_data(pose,b);kind=box[2]
            if kind=='pick':
                self.warnings.append(['unbound pick',r['name']]);continue
            layer=64 if kind in ('glazing','window') or (cat in ('Glazing','Windows') and kind not in ('sill','jamb','lintel','wall')) else 1
            m=np.array(box[0]).reshape(3,4);c=m[:,3];s=box[1]
            support=kind in ('floor','landing','tread','stair','step','platform','pavement','street','ramp','roof','terrain') or (cat in ('Roof','Floor','RoofAccess','Slabs','Sitework','Path','Ceilings','Stairs','Ground','Streets','Paving') and max(s[0],s[2])>1.2 and s[1]<.7)
            if support:self.support.append(len(self.static))
            # Only opaque, broad faces. Never occlude through nominally clear frame or window boxes.
            thick=sorted(s)
            if layer==1 and thick[0]>.055 and thick[1]>1.12 and thick[2]>1.25 and (kind in ('wall','floor','roof','landing') or cat in ('Slabs','Walls','Partitions','Shell','Ceilings','Roof','Roofs','Ceiling','Envelope','Flooring','Structure')):
                self.occluders.append(len(self.static))
            self.static.append([*box,idx,layer,r['id']])
    def record(self,r,kind,key,initial,method):
        a=r.get('action',{})
        self.inventory.append(dict(id=r['id'],name=r['name'],school=self.k,building=str(r['building_id']),floor=r['floor_id'],room=str(r['room_id']),type=kind,initial=initial,controls=key,mode=a.get('mode','button'),axis=a.get('axis',''),travel=a.get('travel',0.),pivot=point(tx(r['matrix'])[:3,3]),source='derived from authored mesh' if method=='plate' else 'Blender',binding=method,status='TESTING',issues=[]))
    def register(self,r,pose):
        k=self.k;kind=motion_kind(k,r);a=r['action'];group=action_group(k,r,kind)
        initial,spec=motion(r,k,kind)
        b=region(r);idx=self.room_index(r)
        boxes=[box_data(np.eye(4),bb) for bb in r.get('boxes',[])]
        method='authored'
        if not boxes:
            # Movable decorations without their own solid use a thin selectable proxy.
            # Parent furniture and the original window barrier retain physical contact.
            bb=np.asarray(self.table[r['gid']]['aabb'])
            m=np.eye(4);m[:3,3]=(bb[0]+bb[1])*.5
            if a['mode']!='fold':
                boxes=[[flat(m),point(np.maximum(bb[1]-bb[0],.009)),'pick']]
            method='bounds-pick' if boxes else 'linked carrier'
        if kind=='light' and not self.circuits[group]:
            method='emissive control'
        piece=dict(name=part_id(r),base=flat(pose),boxes=boxes,spec=spec,initial=initial)
        group_id=kind+'/'+str(group)
        if group_id not in self.groups:
            self.groups[group_id]=dict(kind=kind,room=idx,initial=initial,parts=[],group=str(group))
        self.groups[group_id]['parts'].append(piece)
        self.record(r,kind,group_id,initial,method)
        self.actuated[r['name']]=group_id
    def wall_switches(self,r):
        group=lamp_group(self.k,r)
        if 'Led' not in r['materials'] or not self.circuits[group]:return
        pos,t=self.arrays(r['gid'])
        raw=t[t[:,3]==r['materials'].index('Led'),:3].ravel()
        if not len(raw):return
        v=pos[np.unique(raw),:3]
        pose=tx(r['matrix'])
        # The authored switch has two .009 × .002 × .003 LED blocks, 52 mm apart.
        # Exclude low socket plates and unrelated equipment. Coalesce co-located LED faces.
        centers=[]
        for u in v:
            if not any(np.linalg.norm(u-p)<.069 for p in centers):centers.append(u)
        for i,org in enumerate(centers):
            near=v[np.linalg.norm(v-org,axis=1)<.069]
            low=near.min(0);high=near.max(0);size=high-low
            if not (.052<=size[1]<=.060 and .007<=max(size[0],size[2])<=.012):continue
            center=(low+high)*.5
            # Original face normal is +Z in Godot when the authoring yaw is zero.
            ref=(r['id'],str(i))
            if 'DoorSwitch' in r['name']:yaw=180
            elif 'Entrance.Switches' in r['name']:yaw=min([(12.443,-.248,180),(7.211,-11.753,0),(26.752,-4.664,-90),(4.7659,-2.514,-90),(4.7659,-9.554,-90)],key=lambda p:np.linalg.norm(center[[0,2]]-p[:2]))[2]
            else:yaw=0
            b=np.eye(4);b[:3,:3]=rotation((0,0,yaw));b[:3,3]=center-b[:3,:3]@np.array([.014,0,.002])
            plate=pose@b
            key='light/'+group;uid='BW.'+r['name']+'.switch.'+str(i)
            item=self.groups.setdefault(key,dict(kind='light',group=group,room=self.room_index(r),initial=1.,parts=[]))
            item['parts'].append(dict(name=uid,base=flat(plate),boxes=[[flat(np.eye(4)),[.084,.136,.028],'pick']],spec={'mode':'light'},initial=1.,plate=True))
            self.record({**r,'id':uid,'name':uid,'matrix':(np.column_stack((C.T@plate[:3,:3]@C,C.T@plate[:3,3]))).tolist()},'light',key,1.,'plate')
    def output(self):
        self.prepare()
        k=self.k;f=P/'reports/upstream'/(k+'_rain.json')
        audit=add_flights(self.static)
        dump(P/'reports/navigation'/(k+'_flights.json'),audit)
        roof=load(f)
        placement=load(self.work/'placements.json')
        spawn={'hanasakigawa':[0.,0.,5.38],'haneoka':[0.,0.,4.86],'tsukinomori':[0.,-.09,6.2]}[k]
        spawn_pitch={'hanasakigawa':3.,'haneoka':6.,'tsukinomori':10.}[k]
        bookmarks=P/'resources/schools'/(k+'_places.json')
        places=load(bookmarks) if bookmarks.exists() else []
        data=dict(schema=3,school=k,version=SCHOOLS[k][1],source=self.meta['sha256'],banks=load(self.work/'resources.json'),materials=placement['materials'],draws=placement['groups'],static=self.static,rooms=self.rooms,occluders=self.occluders,lights=self.lamps,lifts=self.lifts,clocks=self.clocks,moving=self.groups,spawn=spawn,pitch=spawn_pitch,roof=roof,places=places)
        raw=json.dumps(data,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode()
        (self.dest/'campus.bw').write_bytes(zlib.compress(raw,4))
        dump(P/'reports/interaction'/(k+'.json'),self.inventory,None)
        debug=dict(k=k,source=self.meta['sha256'],static=len(self.static),static_boxes=Counter(b[2] for b in self.static),interactive_groups=len(self.groups),groups=Counter(r['kind'] for r in self.groups.values()),motion_parts=sum(len(r['parts']) for r in self.groups.values()),plates=sum(p.get('plate',False) for g in self.groups.values() for p in g['parts']),light_points=len(self.lamps),circuits=len(self.circuits),occluders=len(self.occluders),rooms=len(self.rooms),warnings=self.warnings,bytes=len(raw),sha=sha(self.dest/'campus.bw'))
        dump(P/'reports/upstream'/(k+'_runtime.json'),debug)
        print('STAGE',k,len(raw),len(self.static),len(self.groups),dict(debug['groups']),len(self.warnings),debug['plates'],flush=True)
if __name__=='__main__':
    for k in [a for a in sys.argv if a in SCHOOLS] or SCHOOLS:Stage(k).output()


