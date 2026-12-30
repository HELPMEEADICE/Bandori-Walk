"""Build a material-aware mesh stream + spatial groups, without flattening live assemblies."""
from resources import *
import struct,time,itertools,os
FORM=3
DETAIL={'Desk','Desks','Furniture','ClubFurniture','StudentDesks','Equipment','Belongings',
        'Storage','Interior','Lockers','Stationery','Fixtures','Sanitary','Lights','Lighting',
        'Teaching','Props','Seating','Instruments','InteriorTrim','Services'}

def detail_distance(r,size,foliage,glass):
    """Camera range for non-structural details. Zero keeps the full campus range."""
    if foliage:
        if size<.6:return 22
        if size<1.3:return 34
        if size<2.5:return 48
        if size<4:return 72
        return 0
    if r['type']=='FONT':return min(110,max(14,round(size*52)))
    if r['category'] in DETAIL and size<7:
        return min(52,max(12,round(12+size*8)))
    if glass or r['category'] in ('Doors','Windows','Glazing'):return 0
    if size<.25:return 14
    if size<.5:return 20
    if size<1.1:return 34
    return 0
class Builder(Library):
    def init(self):
        self.bank=self.work/'banks';self.bank.mkdir(exist_ok=True)
        self.catalog=[];self.lookup={};self.draw_calls=defaultdict(list)
        self.keylist=[];self.gids={};self.direct={};self.src_faces=Counter()
        self.bad=Counter();self.maximum=0;self.totals=Counter()
        self.initial=time.monotonic()
    def layout(self,r):
        info=self.table[r['gid']]
        result={}
        for j in info['used']:
            mat=r['materials'][j]
            assert mat
            tag='__palette__' if mat in self.pal else mat
            result.setdefault(tag,[]).append(j)
        return list(result.items())
    def matid(self,name,r):
        fields={f:r[f] for f in self.attrs.get(name,[]) if f in r}
        if name in self.sets['lamp'] and fixture(self.k,r):
            fields.update(group=lamp_group(self.k,r),room=str(r['room_id']),building=str(r['building_id']))
        key=name+json.dumps(fields,sort_keys=True)
        if key not in self.lookup:
            self.lookup[key]=len(self.catalog);self.catalog.append([name,fields])
        return self.lookup[key]
    def place(self):
        distances=defaultdict(list)
        for r in self.records:
            gid=self.key(r);g=self.table[gid[0]]
            if gid not in self.gids:
                self.gids[gid]=len(self.keylist);self.keylist.append((r,self.layout(r)))
            idx=self.gids[gid]
            layout=self.keylist[idx][1]
            tr=tx(r['matrix']);a,b=np.asarray(r['bounds']);center=xyz((a+b)*.5)
            size=float(max(b-a))
            foliage=r['category'] in {'Trees','Planting','Vegetation','Understorey','Horticulture','FrontGardens'} or any(tag in self.sets['leaf'] for tag,slots in layout)
            glass=any(name in self.sets['transparent'] for name,slots in layout)
            shadow=True
            # Small text and fittings have deliberately conservative size-dependent fade ranges.
            close='FONT'==r['type'] or size<.5
            draw_class=2 if foliage else (3 if glass else (1 if close else 0))
            far=0
            if close:far=32 if size<.25 else 48 if size<.7 else 110
            elif (size<1.1 and not foliage and not glass):far=75
            elif size<2 and not glass and not foliage and r['category'] in {'Desk','Desks','Furniture','StudentDesks','Equipment','Belongings','Storage','Interior','Lockers','Stationery','Fixtures','Sanitary'}:far=98
            if foliage and size<1.2:far=92
            if foliage and size>3:far=0
            # Do not combine transparent panes in unrelated locations or the lift controllers.
            single=(r['name'] in self.lift_set or glass or 'time_hand' in r)
            unit=12.0 if not foliage else 19.
            cell=(int(center[0]//unit),int(center[1]//3.5),int(center[2]//unit)) if not single else r['name']
            materials=tuple(self.matid(tag,r) for tag,_ in layout)
            group=(idx,materials,draw_class,far,cell)
            self.draw_calls[group].append([r['name'] if self.follow(r) or 'time_hand' in r else '',flat(tr)])
            distances[group].append((detail_distance(r,size,foliage,glass),center))
            self.src_faces[r['id']]=g['t']
        assert len(self.src_faces)==len(self.records)
        groups=[]
        for (idx,mats,c,far,cell),members in self.draw_calls.items():
            for j in range(0,len(members),64):
                sub=members[j:j+64]
                if len(sub)>1:self.totals['multimesh_nodes']+=1;self.totals['batched_instances']+=len(sub)
                # A shared MultiMesh bound covers the entire cell. Include all members
                # until the nearest one has left the desired range.
                items=distances[(idx,mats,c,far,cell)][j:j+64]
                limit=0
                if all(a for a,_ in items):
                    span=np.ptp([p for _,p in items],axis=0)
                    limit=max(a for a,_ in items)+math.ceil(np.linalg.norm(span)*.5)
                groups.append([idx,list(mats),c,far,sub,limit])
                self.totals['draw_surfaces']+=len(mats)
        self.totals.update({'mesh_resources':len(self.keylist),'draw_nodes':len(groups),'all_placed_triangles':sum(self.src_faces.values()),'visual_objects':len(self.records),'materials':len(self.catalog)})
        dump(self.work/'placements.json',dict(schema=FORM,groups=groups,materials=self.catalog),None)
        dump(self.d/'faces_by_asset.json',dict(self.src_faces),None)
    def write(self,r,layout,stream):
        g=self.table[r['gid']];v,i=self.arrays(r['gid'])
        aabb=np.array(g['aabb'],np.float32)
        inv=1/np.maximum(aabb[1]-aabb[0],1.e-6)
        stream.write(struct.pack('<I',len(layout)))
        total=0
        lut=np.array([self.pal.get(m,-1) for m in r['materials']],np.float32)
        for tag,slots in layout:
            ids=(i[:,3]==slots[0]) if len(slots)==1 else np.isin(i[:,3],slots)
            faces=i[ids]
            total+=len(faces)
            active=faces[:,:3].ravel()
            # Stable O(n) remapping of split corner indices. Corner normals and UV seams stay intact.
            used=np.zeros(len(v),bool);used[active]=True
            table=np.cumsum(used,dtype=np.int32)-1
            indexes=table[active]
            verts=v[used]
            pos=verts[:,:3].copy()
            uv2=np.zeros((len(verts),2),np.float32)
            has_uv2=tag=='__palette__' or tag in self.sets['leaf'] or tag in self.sets['transparent']
            if tag=='__palette__':uv2[indexes,0]=np.repeat(lut[faces[:,3]],3)
            if tag in self.sets['leaf'] or tag in self.sets['transparent']:
                uv2[:,1]=np.clip((pos[:,1]-aabb[0,1])*inv[1],0.,1.)
                if tag in self.sets['transparent']:uv2[:,0]=np.clip((pos[:,0]-aabb[0,0])*inv[0],0.,1.)
            if g['degenerate']:
                a,b,c=[pos[indexes[j::3]] for j in range(3)]
                keep=np.sum(np.cross(b-a,c-a)**2,axis=1)>=1.e-22
                self.bad[r['gid']]+=int(np.sum(~keep))
                indexes=indexes.reshape(-1,3)[keep].ravel()
            # Text from curves duplicates plain polygon corners. Share identical corners only.
            if not g['uv'] and len(verts)>24:
                _,first,inverse=np.unique(verts.view(np.dtype((np.void,48))).ravel(),return_index=True,return_inverse=True)
                indexes=inverse[indexes].astype(np.int32);verts=verts[first];pos=pos[first];uv2=uv2[first]
            assert len(verts)>0 and len(indexes)>0,r['gid']
            flags=int(has_uv2) | (int(tag in self.sets['transparent'])<<1)
            stream.write(struct.pack('<III',len(verts),len(indexes),flags))
            for w in [pos,verts[:,3:6],verts[:,6:10],verts[:,10:12]]:stream.write(np.ascontiguousarray(w))
            if has_uv2:stream.write(np.ascontiguousarray(uv2))
            stream.write(np.ascontiguousarray(indexes,dtype='<i4'))
            self.totals['vertices']+=len(verts);self.totals['indices']+=len(indexes);self.totals['unique_surfaces']+=1
        assert total==len(i)
    def run(self):
        self.init();self.place()
        chunks=[];b=0
        print(self.k,'placement',dict(self.totals),flush=True)
        if '--placement' in sys.argv:return
        while b<len(self.keylist):
            f=self.bank/('%04d.bwm'%len(chunks));tmp=f.with_suffix('.writing')
            begin=b
            with open(tmp,'wb') as out:
                while b<len(self.keylist) and out.tell()<60*1024**2 and b-begin<450:
                    self.write(*self.keylist[b],out)
                    b+=1
            tmp.replace(f)
            chunks.append(dict(file=f.name,first=begin,count=b-begin,size=f.stat().st_size,hash=sha(f)))
            if len(chunks)%4==0:print('  ',self.k,len(chunks),b,round(time.monotonic()-self.initial,2),flush=True)
        report=dict(schema=FORM,school=self.k,source=self.meta['sha256'],filter='degenerate text triangles only, squared cross < 1e-22',removed=dict(self.bad),chunks=chunks,counts=dict(self.totals))
        dump(P/'reports/upstream'/(self.k+'_batch.json'),report)
        dump(self.bank/'index.json',report)
        print('DONE',self.k,len(chunks),self.totals,flush=True)
if __name__=='__main__':
    for k in [q for q in sys.argv if q in SCHOOLS] or SCHOOLS:Builder(k).run()
