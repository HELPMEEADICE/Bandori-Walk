"""Build per-school lighting patches without changing any source mesh or page."""
from pathlib import Path
import hashlib, json, math, re, zlib, collections
import numpy as np

root=Path(__file__).resolve().parents[2]
reports=root/'reports/lights010'
def xyz(v):
    x,y,z=v
    return [round(x,5),round(z,5),round(-y,5)]
def avg(ls):
    return [sum(a)/len(ls) for a in zip(*ls)]
def write(path,obj):
    path.write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':')),encoding='utf8')
def build(folder):
    school=folder.name
    raw=(folder/'campus.bw').read_bytes()
    d=json.loads(zlib.decompress(raw))
    src=json.loads((reports/(school+'.json')).read_text())
    rooms=d['rooms']
    devices=d['moving']
    byroom=collections.defaultdict(list)
    original=d['lights']
    def room_index(b,f,r):
        row=[b,str(f),r]
        if row not in rooms:rooms.append(row)
        return rooms.index(row)
    for a in original:
        b,r=a['building'],a['room']
        opts=[i for i,(w,f,k) in enumerate(rooms) if w==b and k==r]
        floor=re.match(r'F(\d+)\.',a['id'])
        i=opts[0] if len(opts)==1 and r!='Corridor' else room_index(b,floor[1] if floor else round(a['pos'][1]/3.6),r)
        if school=='hanasakigawa' and r in ('Gym_roof','Pool_envelope'):
            # The play floor and its overhead grid have separate source labels.
            i=room_index(b,1,'Gym_court' if b=='Gym' else 'Pool_deck')
        byroom[i].append(a)
    doors=collections.defaultdict(list)
    windows=collections.defaultdict(list)
    old=collections.defaultdict(list)
    additions={}
    bindings={}
    for key,a in devices.items():
        p=a['parts'][0]
        i=a['room']
        if a['kind']=='door':doors[i].append(p['base'][3::4])
        if a['kind'] in ('window','curtain'):windows[i].append(p['base'][3::4])
        if a['kind']=='light':
            old[i].append(key)
            if not any(x['group']==a['group'] for x in byroom[i]):
                byroom[i].append(dict(id=p['name']+'.derived',group=a['group'],pos=[x+y for x,y in zip(p['base'][3::4],(0,-.13,0))],size=.65,base=9,energy=8))
    for key,(kind,mesh,mats,dims,pos,r) in src.items():
        if kind!='MESH' or not r:continue
        emergency='Egress' in mats or 'Emergency.exit' in key or 'ExitTeal' in mats
        board='Board.valance' in key and 'Lamp' in mats
        panel=school=='haneoka' and mesh.startswith('Plant.Lamp.') and 'Luminaire' in key
        tube=panel or ('Fluorescent' in key and 'Lamp' in mats) or key in ['C2-A.Astronomy.Light.A','C2-A.Astronomy.Light.B']
        if not (tube or board or emergency):continue
        opts=[i for i,v in enumerate(rooms) if v[2]==r]
        if 'Egress' in mats and r=='Corridor':
            opts=[i for i in opts if key.startswith('F'+rooms[i][1]+'.'+rooms[i][0]+'.')]
        if len(opts)!=1:continue
        i=opts[0]
        ls=byroom[i]
        p=xyz(pos)
        p[1]-=.17
        if tube and any(math.dist(p,a['pos'])<.48 and 'Ambient' not in a['id'] and '.Fill.' not in a['id'] for a in ls):continue
        ls.append(dict(id=key+'.derived',pos=p,group=ls[0]['group'] if ls else key,base=1.8 if emergency else (29 if board else 18),energy=15,size=.16 if emergency else (3.2 if board else 1.24),emergency=emergency,board=board))
    # For an enclosed doorway without a lamp, use the room slab as the ceiling projection.
    for i,ds in doors.items():
        b,f,r=rooms[i]
        if byroom[i] or r=='Global' or f=='0' or b=='Hutch':continue
        slabs=[a for a in d['static'] if a[3]==i and a[2]=='floor']
        if not slabs:continue
        t,s,*_=max(slabs,key=lambda a:a[1][0]*a[1][2])
        x,y,z=t[3::4]
        byroom[i].append(dict(id=r+'.retrofit',group=r,pos=[x,y+s[1]/2+2.9,z],size=1.18,base=55,energy=38,housing=True))
    # Shared volumes may have only a doorway label. Use the measured lintel axis.
    for i,ds in doors.items():
        b,f,r=rooms[i]
        if school!='hanasakigawa' or r not in ('Gym_foyer','Hall_foyer') or byroom[i]:continue
        for j in range(0,len(ds)-1,2):
            p=avg(ds[j:j+2])
            p[1]+=2.75
            byroom[i].append(dict(id=r+str(j)+'.retrofit',group=r,pos=p,size=1.08,base=18,energy=14,housing=True))
    floors=collections.defaultdict(list)
    walls=[]
    for t,s,k,i,mask,name in d['static']:
        if k=='floor' and abs(t[5])>.98:
            floors[i].append((s[0]*s[2],t[7]+s[1]/2))
        if mask!=1 or k not in ('solid','wall') or s[1]<1.85 or min(s[0],s[2])>.52 or max(s[0],s[2])<.42:continue
        if abs(t[5])<.98:continue
        j=0 if s[0]<s[2] else 2
        walls.append((t[3::4],s[1],s[j],s[2-j],[t[j],0,t[8+j]],name,rooms[i][0]))
    used=[]
    def wall(center,target,height,reverse=False):
        choices=[]
        x,y,z=target
        for (cx,cy,cz),h,w,length,n,name,wing in walls:
            if wing!=b:continue
            if abs(height-cy)>h/2-.13 or math.hypot(cx-x,cz-z)>length*.5+22:continue
            nx,_,nz=n
            side=1 if (center[0]-cx)*nx+(center[2]-cz)*nz>0 else -1
            nx*=side
            nz*=side
            limit=length*.5-.19
            q=min(limit,max(-limit,(x-cx)*nz-(z-cz)*nx))
            px=cx+nz*q+nx*(w*.5+.023)
            pz=cz-nx*q+nz*(w*.5+.023)
            dist=math.hypot(px-x,pz-z)
            if dist>21 or any(math.dist([px,height,pz],p)<.38 for p in used):continue
            score=dist+.18*math.hypot(px-center[0],pz-center[2])+.45*abs(cy-height)
            choices.append((score,[px,height,pz],nx,nz,name))
        if not choices:return None
        _,p,nx,nz,name=min(choices)
        alternatives=sorted(choices)[:18]
        used.append(p)
        return p,nx,nz,name,alternatives
    lights=[]
    audit=[]
    idx={}
    for i,ls in sorted(byroom.items()):
        if not ls:continue
        b,f,r=rooms[i]
        uid='/'.join(rooms[i])
        passage=bool(re.search(r'Corridor|Landing|[Ss]tair|[-_]Hall$|_hall$|Foyer|foyer|Genkan',r))
        stair=bool(re.search('stair|landing',r,re.I) or any(s[3]==i and s[2]=='stair' for s in d['static']))
        regular=[a for a in ls if not a.get('emergency')]
        center=avg([a['pos'] for a in regular or ls])
        if len(regular)>3:
            for a in regular:
                if '.Fill.' in a['id'] or 'Ambient' in a['id'] or (r=='C2-A' and a in original):
                    a['base']*=.12
        if r=='C2-A':
            for a in regular:
                if not a['id'].endswith('.derived'):a['base']=5
        ds=sorted(doors[i],key=lambda p:math.dist(p,center))
        win=avg(windows[i]) if windows[i] else None
        axis=max([0,2],key=lambda j:np.ptp([a['pos'][j] for a in regular or ls]))
        if win and not passage:
            j=max([0,2],key=lambda j:abs(center[j]-win[j]))
            if np.ptp([a['pos'][j] for a in regular or ls])>1:axis=j
        rows=[a for a in regular if not a.get('board') and 'Ambient' not in a['id'] and '.Fill.' not in a['id']]
        if passage or not rows or any(a.get('outdoor') for a in regular):rows=regular
        ordered=sorted(set(round(a['pos'][axis],1) for a in rows),reverse=bool(win and win[axis]>center[axis]))
        circuits=collections.defaultdict(list)
        occupied={}
        for a in ls:
            p=a['pos']
            a.update(building=b,room=r,floor=f,uid=uid,index=i)
            a.setdefault('outdoor',False)
            name=a['id']
            family='exit' if a.get('emergency') else 'street' if a['outdoor'] else 'board' if a.get('board') else 'warm' if re.search('Sconce|Chandelier|DeskLamp|Lantern|TwinShade|MirrorBar',name,re.I) else 'tube' if re.search('Fluorescent|Luminaire|Batten|BoxLight|Astronomy|Luminaires',name,re.I) else 'led'
            a.update(family=family,public=passage or stair)
            if family=='board':
                v=np.array(center)-p
                v[1]=-3
                a['axis']=(v/np.linalg.norm(v)).tolist()
            if family in ('exit','board','warm'):zone=family
            elif passage or a['outdoor']:zone='section%02d'% (ordered.index(round(p[axis],1))//3)
            elif r=="C2-A":zone="main"
            elif len(regular)>=3 and len(ordered)>=3:
                zone=(['window','middle','aisle'] if win else ['A','B','C'])[min(2,3*min(range(len(ordered)),key=lambda j:abs(ordered[j]-p[axis]))//len(ordered))]
            else:zone='main'
            a['rotate']=school=='haneoka' and ('Luminaire' in name or 'Fluorescent' in name)
            voxel=tuple(map(math.floor,p))
            if family!='exit':zone=occupied.setdefault(voxel,zone)
            a['circuit']=uid+'/'+zone
            a['slot']=idx.setdefault(a['circuit'],len(idx)+1)
            circuits[zone].append(a)
            lights.append(a)
        for key in old[i]:
            a=devices[key]
            if a['parts'][0]['boxes'][0][2]=='pick':
                bindings[key]=uid
                used.extend(part["base"][3::4] for part in a["parts"])
            else:
                near=min(regular or ls,key=lambda z:math.dist(z['pos'],a['parts'][0]['base'][3::4]))
                bindings[key]=near['circuit']
        zones=[k for k in circuits if k!='exit']
        existing=bool(old[i] and school!='tsukinomori')
        if not zones or all(a['outdoor'] for a in ls):continue
        banks=[[k] for k in zones] if passage else [zones]
        for bank in banks:
            batch=[x for k in bank for x in circuits[k]]
            mid=avg([a['pos'] for a in batch])
            if existing and len(zones)==1 and not stair:continue
            for side in range(2 if stair else 1):
                target=mid.copy()
                height=mid[1]-1.65
                if ds and not passage:
                    target=ds[side%len(ds)]
                    height=target[1]+1.22
                    if target[1]>mid[1]-2:height=mid[1]-1.65
                elif side:target[axis]+=2.8
                # A high roof, mid-flight luminaire or pool basin is not a standing surface.
                if f.isdigit() and int(f)>0:
                    level=int(f)-1
                    if school=='tsukinomori':
                        height=4.2*level+1.28
                    elif school=='haneoka':
                        height=3.6*level+1.58
                    else:
                        height=3.6*level+1.22
                if floors[i] and r not in ('Pool_deck','Global'):
                    height=max(floors[i])[1]+1.22
                height=max(1.16,height)
                found=wall(mid,target,height)
                if not found:
                    for dy in [.18,-.18,.42,-.42,.65,-.65]:
                        if height+dy<1:continue
                        found=wall(mid,target,height+dy)
                        if found:break
                if not found:
                    audit.append([uid,bank,'no wall'])
                    continue
                (x,y,z),nx,nz,surface,choices=found
                if r=="C2-A":
                    choices.sort(key=lambda row:row[0]+(15 if row[1][0]>-76 else 0))
                mounts=[]
                for _,(px,py,pz),vx,vz,n in choices:
                    mounts.append([[vz,0,vx,px,0,1,0,py,-vx,0,vz,pz],n])
                buttons=bank+(['all'] if len(bank)>1 and not existing else [])
                for j,k in enumerate(buttons):
                    dx=(j//3-(math.ceil(len(buttons)/3)-1)*.5)*.102
                    dy=(min(3,len(buttons)-3*(j//3))-1)*.024-(j%3)*.048
                    key='electric/'+uid+'/'+k+'/'+str(side)
                    t=[nz,0,nx,x+nz*dx,0,1,0,y+dy,-nx,0,nz,z-nx*dx]
                    additions[key]=dict(kind='light',room=i,initial=0,group=uid if k=='all' else uid+'/'+k,wall=surface,bank=uid+"/"+bank[0]+"/"+str(side),mounts=mounts,offset=[dx,dy,0],parts=[dict(name=key,base=t,boxes=[[[1,0,0,0,0,1,0,0,0,0,1,.008],[.095,.046,.036],'pick']],spec=dict(mode='light'),initial=0,rocker=True)])
    assert len(idx)<1900
    assert all(a['family']=='exit' or a['outdoor'] or a['circuit'] in {x['group'] for x in additions.values()} or a['uid'] in bindings.values() or a['circuit'] in bindings.values() for a in lights)
    for a in lights:
        if a['room']=='Corridor':assert a['id'].startswith('F'+a['floor']+'.'),a
    patch=dict(source=hashlib.sha256(raw).hexdigest(),lights=lights,rooms=rooms,moving=additions,bindings=bindings)
    write(folder/'electric010.bw',patch)
    write(reports/(school+'.unplaced.json'),audit)
    print(school,len(lights),len(idx),len(additions),len(bindings),len(audit),len(set(a['uid'] for a in lights)))
    # 1 m voxels, stored as little-endian circuit IDs plus a radial falloff.
    atlas=np.zeros((30,384,384,3),np.uint8)
    for a in lights:
        if a['family']=='exit':continue
        x,y,z=a['pos']
        x+=192
        z+=224
        y+=2
        radius=5.6 if a['size']<3 else 7.2
        sl=tuple(slice(max(0,int(c-r)),min(m,int(c+r+1))) for c,r,m in [(y,5,30),(z,radius,384),(x,radius,384)])
        if any(s.stop<=s.start for s in sl):continue
        Y,Z,X=np.ogrid[sl]
        dy=Y+.5-y
        dist=((X+.5-x)**2+(Z+.5-z)**2)/radius**2+((dy+1.15)/3.35)**2
        strength=np.clip((1-dist)*255,0,255).astype('uint8')
        strength[dy[:,0,0]>1]=0
        sub=atlas[sl]
        mask=strength>sub[:,:, :,2]
        sub[mask,0]=a['slot']%256
        sub[mask,1]=a['slot']//256
        sub[mask,2]=strength[mask]
    # Resolve the nearest-cell approximation at emitter centres.
    for a in lights:
        if a['family']=='exit':continue
        x,y,z=np.floor(np.array(a['pos'])+[192,2,224]).astype(int)
        if 0<=x<384 and 0<=y<30 and 0<=z<384:
            atlas[y,z,x,:2]=[a['slot']%256,a['slot']//256]
    (folder/'grid010.bw').write_bytes(zlib.compress(atlas.tobytes()))
for folder in sorted((root/'assets/schools').glob('*')):
    if (folder/'campus.bw').exists():build(folder)
