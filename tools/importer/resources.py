"""Shared runtime conventions, in metres. Transform rows on disk are 3x4."""
from pathlib import Path
import sys, json, hashlib, math, numpy as np
from collections import Counter,defaultdict
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sources import P,dump,sha,root,blend,SCHOOLS
C=np.array([[1.,0.,0.],[0.,0.,1.],[0.,-1.,0.]])
def xyz(o):
    return np.array([o[0],o[2],-o[1]],float)
def point(p,d=6):
    return [round(float(v),d) for v in p]
def tx(b):
    t=np.eye(4);m=np.array(b).reshape(-1,4)
    t[:3,:3]=C@m[:3,:3]@C.T;t[:3,3]=C@m[:3,3]
    return t
def flat(t):return np.round(t[:3,:],7).ravel().tolist()
def load(p):return json.loads(Path(p).read_text(encoding='utf-8'))
def region(r):return str(r['building_id']),str(r['floor_id']),str(r['room_id'])
def lamp_group(k,r):
    b,fl,room=region(r);a=r.get('action',{})
    if k=='hanasakigawa':return b+'/'+fl+'/'+room
    if k=='haneoka':
        return str(r.get('HNK_LampOwner') or a.get('owner') or (r['id'] if a.get('mode')=='toggle' else b+'/'+fl+'/'+room))
    return str(r.get('motion_carrier') or r.get('parent') or r['id'])
def fixture(k,r):
    a=r.get('action',{})
    if k=='hanasakigawa':return r['category'] in {'Lights','Lighting','Stair.Lights','Finishes','Shell','CoveredWalk','Exterior','Lobby','Stage'}
    if k=='haneoka':return bool(r.get('HNK_LampOwner') or 'HNK_Lamp' in r or a.get('mode')=='toggle')
    return a.get('mode')=='switch' or r.get('category')=='Streetlights'
class Library:
    def __init__(self,k):
        self.k=k;self.d=P/'reports/raw'/k;self.work=P/'.work'/k
        self.dest=P/'assets/schools'/k;self.dest.mkdir(exist_ok=True,parents=True)
        self.table=load(self.d/'geometry.json')
        self.meta=load(self.d/'master.json')
        self.lifts=load(self.d/'lifts.json') if k=='haneoka' else {}
        self.lift_set=set(self.lifts.get('visuals',[])) | set(self.lifts.get('followers',{}))
        self.objects=load(self.d/'members.json')
        self.by_name={r['name']:r for r in self.objects}
        self.by_id={r['id']:r for r in self.objects}
        assert len(self.objects)==len(self.by_id)
        self.records=[r for r in self.objects if r.get('gid')]
        self.pal=load(P/'reports/palette_slots.json')[k]
        self.attrs=load(P/'reports/material_attributes.json')[k]
        self.sets={t:set(v) for t,v in load(P/'reports/material_sets.json')[k].items()}
        self.raw=np.memmap(self.work/'geometry.bin',mode='r',dtype=np.uint8)
    def arrays(self,gid):
        g=self.table[gid];offset=g['offset'];count=g['v']
        v=np.ndarray((count,12),np.dtype('<f4'),self.raw,offset=offset)
        i=np.ndarray((g['t'],4),np.dtype('<i4'),self.raw,offset=offset+count*48)
        return v,i
    def world_points(self,r):
        m=tx(r['matrix'])
        return self.arrays(r['gid'])[0][:,:3]@m[:3,:3].T+m[:3,3]
    def follow(self,r):
        if r['name'] in self.lift_set:return True
        own=self.by_name.get(r['parent'])
        return bool('action'in r or (own and 'action' in own))
    def key(self,r):
        return r['gid'],tuple(r['materials'])

