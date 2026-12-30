"""Join anonymous draw members to source geometry, preserving school and rest poses."""
from pathlib import Path
from collections import defaultdict,Counter
import json,zlib,math,re,hashlib
root=Path(__file__).resolve().parents[2]
out=root/'reports/windows019'
for school in ['hanasakigawa','tsukinomori','haneoka']:
 folder=root/'assets/schools'/school
 buf=(folder/'campus.bw').read_bytes()
 d=json.loads(zlib.decompress(buf))
 src=json.loads((out/(school+'.json')).read_text())
 existing={p['name'] for g in d['moving'].values() for p in g['parts']}
 slots=defaultdict(list)
 for i,g in enumerate(d['draws']):
  for j,(label,t) in enumerate(g[4]):
   if not label:slots[tuple(round(a,1) for a in t[3::4])].append((i,j,t))
 rooms={a[2]:i for i,a in enumerate(d['rooms'])}
 additions={}
 audit={}
 for name,v in src.items():
  mesh,n,mats,dims,xyz,parent,props,bounds,room,action=v
  if name in existing:
   audit[name]='registered'
   continue
  pane=mesh.startswith('Sash.') and school=='hanasakigawa'
  gather='.Curtain.Gather' in name and school=='tsukinomori'
  if not (pane or gather):
   if mesh.startswith("Opening.('"):audit[name]='assembly/'+mesh.split("'")[1]
   elif re.search('curtainwall|atrium|facade|rooflight',mesh,re.I):audit[name]='special_candidate'
   elif re.search('rail|track|carrier',name,re.I):audit[name]='hardware_candidate'
   elif re.search('sash|blind|curtain|drap|window|glass',name,re.I):audit[name]='review'
   continue
  pt=(xyz[0],xyz[2],-xyz[1])
  matches=[r for r in slots[tuple(round(a,1) for a in pt)] if math.dist(r[2][3::4],pt)<.0001]
  if not matches:
   matches=[r for arr in slots.values() for r in arr if math.dist(r[2][3::4],pt)<.0001]
  assert len(matches)==1,(name,matches)
  i,j,t=matches[0]
  lo=[min(a) for a in zip(*bounds)]
  hi=[max(a) for a in zip(*bounds)]
  x,y,z=[(a+b)*.5 for a,b in zip(lo,hi)]
  w,depth,h=dims
  axis=[1,0,0]
  if pane:
   # Locate the adjacent parallel track at its closed position.
   pairs=[]
   for g in d['moving'].values():
    if g['kind']!='window':continue
    p=g['parts'][0];b=p['base'];s=p['spec']
    delta=[b[a+3]+b[a]*s['closed']-t[a+3] for a in (0,4,8)]
    dx=sum(delta[j]*t[j*4] for j in range(3))
    if abs(delta[1])<.015 and abs(abs(dx)-w)<.12:
     pairs.append((math.hypot(*delta),dx,g))
   dist,dx,g=min(pairs,key=lambda a:a[0])
   assert dist<w+.15,(dist,w,name)
   spec=dict(mode='slide',closed=0,open=math.copysign(min(w*.86,abs(dx)-.07),dx),axis=axis)
   rid=g['room']
  else:
   side=1 if '.Panel.-1' in mesh else -1
   width=float('.'.join(mesh.split('.')[2:4]))
   spec=dict(mode='retract',closed=(width/2-w*.73)*side,open=0,anchor=lo[0] if side>0 else hi[0],span=side*w,axis=axis)
   rid=rooms[room]
  kind='window' if pane else 'curtain'
  box=[[1,0,0,x,0,1,0,z,0,0,1,-y],[w,h,depth],'pick']
  part=dict(name=name,base=t,boxes=[box],spec=spec,initial=int(gather))
  additions[kind+'/'+name]=dict(parts=[part],kind=kind,room=rid,group=name,initial=int(gather),slot=i,member=j)
  audit[name]='derived/'+kind
 print(school,len(additions),Counter(audit.values()))
 (folder/'windows019.bw').write_bytes(json.dumps(dict(source=hashlib.sha256(buf).hexdigest(),moving=additions),separators=(',',':')).encode())
 (out/(school+'.audit.json')).write_text(json.dumps(audit,indent=1))
