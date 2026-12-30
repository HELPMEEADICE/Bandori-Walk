"""Derive per-campus render pages from the unmodified importer exchange. No Blender scene edits."""
from pathlib import Path
import struct, hashlib, json, zlib, os, sys, ctypes as c
from collections import defaultdict, Counter
import numpy as np

P=Path
opt=c.CDLL(os.getenv("MESHOPT_DLL",r"C:\Program Files\Blender Foundation\Blender 5.2\blender.shared\meshoptimizer.dll"))
U,S,F=c.c_void_p,c.c_size_t,c.c_float
simplify=opt.meshopt_simplify
simplify.argtypes=[U,U,S,U,S,S,S,F,c.c_uint,c.POINTER(F)]
simplify.restype=S
scale=opt.meshopt_simplifyScale
scale.argtypes=[U,S,S]
scale.restype=F
cache=opt.meshopt_optimizeVertexCache
cache.argtypes=[U,U,S,S]
cache.restype=None
def read_mesh(f):
    surfaces=[]
    for _ in range(struct.unpack('<I',f.read(4))[0]):
        n,k,b=struct.unpack('<III',f.read(12))
        def block(cols):
            return np.frombuffer(f.read(n*cols*4),'<f4').reshape(-1,cols)
        v=[block(j) for j in ([3,3,4,2,2] if b&1 else [3,3,4,2])]
        surfaces.append((v,np.frombuffer(f.read(4*k),'<u4'),b))
    return surfaces

def merge(parts):
    if len(parts)==1:return parts[0]
    offset=0
    indices=[]
    for v,i,b in parts:
        indices.append(i+offset)
        offset+=len(v[0])
    return [np.concatenate(col) for col in zip(*(v for v,i,b in parts))],np.concatenate(indices),b

def native_levels(f,parts):
    levels=[]
    for v,i,b in parts:
        n,k,count=struct.unpack('<III',f.read(12))
        assert n==len(v[0]) and k==len(i)
        rows=[]
        for _ in range(count):
            dist,size=struct.unpack('<fI',f.read(8))
            idx=np.frombuffer(f.read(size),'<u2' if n<65536 else '<u4').astype('<u4')
            assert idx.max()<n and len(idx)%3==0
            rows.append((dist,idx))
        levels.append(rows)
    return levels

def combine_levels(parts,levels):
    # Select thresholds from real source LODs. Never choose a coarser leaf before its own threshold.
    distances=sorted({d for rows in levels for d,_ in rows})
    if len(distances)>5:distances=[distances[i] for i in np.linspace(0,len(distances)-1,5,dtype=int)]
    result=[]
    for d in distances:
        offset=0
        combined=[]
        for (v,i,b),rows in zip(parts,levels):
            selected=i
            for threshold,indices in rows:
                if threshold<=d:selected=indices
            combined.append(selected+offset)
            offset+=len(v[0])
        result.append((d,np.concatenate(combined)))
    return result

def write_mesh(f,parts,stats,levels=None):
    f.write(struct.pack('<I',len(parts)))
    for slot,(v,indices,b) in enumerate(parts):
        pos=v[0]
        n=len(pos)
        lods=levels[slot] if levels else []
        if not lods and len(indices)>=240 and not b&2:
            unit=scale(pos.ctypes.data,n,12)
            if unit>0:
                tmp=np.empty_like(indices)
                prev=len(indices)
                # Relative geometric error, stored in metres for Godot's projection test.
                # Keep seams, component boundaries and transparent geometry intact.
                for fraction,err in ((.65,.007),(.36,.023),(.16,.07)):
                    target=3*int(len(indices)*fraction/3)
                    error=F()
                    k=simplify(tmp.ctypes.data,indices.ctypes.data,len(indices),pos.ctypes.data,n,12,target,min(.15,err/unit),0,c.byref(error))
                    if k<3 or k>prev*.88:continue
                    out=np.empty(k,'<u4')
                    cache(out.ctypes.data,tmp.ctypes.data,k,n)
                    assert out.max()<n and k%3==0
                    lods.append((max(err*.65,error.value*unit),out))
                    prev=k
        # Only quantize small objects. Protect large walls, transparent panes and shadow silhouettes.
        if not b&6 and np.ptp(pos,axis=0).max()<12 and n>=32:
            b|=8
            stats['packed_vertices']+=n
        f.write(struct.pack('<IIII',n,len(indices),b,len(lods)))
        for a in v+[indices]:f.write(a.tobytes())
        for d,i in lods:
            f.write(struct.pack('<fI',d,len(i)))
            f.write(i.tobytes())
        stats['lod'+str(len(lods))]+=1
        stats['shadow_faces' if b&4 else 'faces']+=len(indices)//3

def pack(school):
    src=P('.work')/school/'banks'
    dest=P('assets/schools')/school
    tmp=P('.work/p16')/school
    tmp.mkdir(exist_ok=True,parents=True)
    enc=(dest/'campus.bw').read_bytes()
    data=json.loads(zlib.decompress(enc))
    lib=json.loads((P('assets/materials')/school/'library.json').read_bytes())['materials']
    def recipe(i):return lib.get(data['materials'][i][0],{})
    index=json.loads((src/'index.json').read_bytes())
    assert index['source']==data['source']
    stats=Counter()
    by_mesh=defaultdict(list)
    for j,g in enumerate(data['draws']):by_mesh[g[0]].append((j,g))
    flags=json.loads((dest/'edges.bw').read_bytes())['flags']
    shadows=defaultdict(list)
    mesh_pages=defaultdict(list)
    meshes={}
    leaf_ids={}
    levels_file=(tmp/"levels.bin").open("rb")
    for chunk in index['chunks']:
        path=src/chunk['file']
        assert hashlib.sha256(path.read_bytes()).hexdigest()==chunk['hash']
        with path.open('rb') as f:
            for mid in range(chunk['first'],chunk['first']+chunk['count']):
                parts=read_mesh(f)
                levels=native_levels(levels_file,parts)
                refs=by_mesh[mid]
                mats=refs[0][1][1]
                assert len(mats)==len(parts)
                stats['src_faces']+=sum(len(i)//3 for v,i,b in parts)
                # Merge only leaves with identical sampler, branch and BRDF. UV2.y remains crown height.
                if any(recipe(m).get('shader')=='foliage' for m in mats) and all(g[1]==mats for j,g in refs):
                    groups=defaultdict(list)
                    group_levels=defaultdict(list)
                    for m,(v,i,b),lod in zip(mats,parts,levels):
                        r=recipe(m)
                        if r.get('shader')=='foliage' and not data['materials'][m][1]:
                            key=tuple(str(r.get(k)) for k in ['leaf_kind','texture','texture_linear','surface'])
                            leaf_ids[m]=m+1
                            v[-1]=v[-1].copy()
                            v[-1][:,0]=m+1
                            m=next((k for k in groups if isinstance(k,tuple) and k[0]==key),(key,m))
                        groups[m].append((v,i,b))
                        group_levels[m].append(lod)
                    levels=[combine_levels(a,group_levels[k]) for k,a in groups.items()]
                    parts=[merge(a) for a in groups.values()]
                    stats['leaf_surfaces_saved']+=len(mats)-len(parts)
                    for j,g in refs:g[1]=[k[1] if isinstance(k,tuple) else k for k in groups]
                lo=np.min([v[0].min(0) for v,i,b in parts],0)
                hi=np.max([v[0].max(0) for v,i,b in parts],0)
                # Keep cross-cell meshes shared in the resident set. Never stream a handle.
                finite=all(g[5]>0 and not any(row[0] for row in g[4]) for j,g in refs)
                points=[]
                for j,g in refs:
                    for label,flat in g[4]:
                        mat=np.array(flat,dtype='f').reshape(3,4)
                        center=mat[:,:3]@((lo+hi)*.5)+mat[:,3]
                        half=np.abs(mat[:,:3])@((hi-lo)*.5)
                        points.extend([center-half,center+half])
                bounds=np.array(points)
                center=(bounds.min(0)+bounds.max(0))*.5
                key=None
                multiple=len({tuple(g[1]) for j,g in refs})>1
                variant_batch=multiple and any(len(g[4])>1 for j,g in refs)
                if finite and not variant_batch and np.ptp(bounds,axis=0).max()<29:
                    key=tuple(np.floor(center/[18,6,18]).astype(int).tolist())
                # Shadow-only cells contain only fixed solids with no alpha test, wind or glass.
                if not finite and len(refs)==1 and len(refs[0][1][4])==1:
                    j,g=refs[0]
                    pennant=flags and any(bounds[:,0].min()-.2<x<bounds[:,0].max()+.2 for x,*_ in flags)
                    if g[2]==0 and g[5]==g[3]==0 and not g[4][0][0] and not pennant and np.ptp(bounds,axis=0).max()<24 and all(not recipe(m).get('alpha_clip') and recipe(m).get('shader','pal') in ('surface','pal','corridor','detail') for m in mats):
                        cell=tuple(np.floor(center/[12,3.6,12]).astype(int).tolist())
                        # Position-only proxy, same front/back faces as the source double-sided solids.
                        shadows[cell].append((j,[([v[0]@mat[:,:3].T+mat[:,3]],i,4) for v,i,b in parts]))
                mesh_pages[key].append((mid,refs,bounds.min(0),bounds.max(0)))
                with (tmp/f'{mid}.mesh').open('wb') as out:write_mesh(out,parts,stats,levels)
        print(school,chunk['file'],flush=True)
    assert not levels_file.read(1)
    levels_file.close()
    assert stats['src_faces']==stats['faces']
    casters=[]
    for cell,items in shadows.items():
        if len(items)<3:continue
        v,i,b=merge([part for j,parts in items for part in parts])
        p,inv=np.unique(v[0],axis=0,return_inverse=True)
        mid=len(by_mesh)+len(casters)
        with (tmp/f'{mid}.mesh').open('wb') as out:write_mesh(out,[([p],inv.ravel()[i].astype('<u4'),4)],stats)
        for j,_ in items:data['draws'][j].append(1)
        casters.append((mid,[],p.min(0),p.max(0)))
        stats['proxy_sources']+=len(items)
    stats['proxies']=len(casters)
    mesh_pages[None].extend(casters)
    banks=[]
    pages=[]
    draws=[]
    for key,items in mesh_pages.items():
        group=[]
        size=0
        for idx,item in enumerate(items):
            group.append(item)
            size+=(tmp/f'{item[0]}.mesh').stat().st_size
            if size<(42000000 if key is None else 5500000) and idx+1<len(items) and len(group)<320:continue
            path='res://assets/schools/'+school+'/p16_%04d.res'%len(banks)
            rows=[]
            base=sum(b['count'] for b in banks if not b['page']) if key is None else 0
            file=tmp/('%04d.stream'%len(banks))
            with file.open('wb') as out:
                for n,(mid,refs,lo,hi) in enumerate(group):
                    out.write((tmp/f'{mid}.mesh').read_bytes())
                    for j,g in refs:
                        g[0]=base+n
                        rows.append([j,g])
                    if not refs:rows.append([-1,[base+n,[],0,0,[],0,2]])
            banks.append(dict(path=path,base=base,count=len(group),page=key is not None,hash=hashlib.sha256(file.read_bytes()).hexdigest()))
            if key is not None:
                a=np.min([row[2] for row in group],0)
                b=np.max([row[3] for row in group],0)
                pages.append(dict(path=path,center=((a+b)/2).tolist(),radius=float(np.linalg.norm(a-b)/2),limit=max(g[5] for j,g in rows),bytes=size,rows=rows))
            else:draws.extend(rows)
            group=[]
            size=0
    assert sorted(j for j,g in draws+[r for p in pages for r in p['rows']] if j>=0)==list(range(len(data['draws'])))
    stats.update(meshes=len(by_mesh),pages=len(pages),banks=len(banks),objects=sum(len(g[4]) for g in data['draws']),resident_draws=len(draws))
    manifest=dict(source=hashlib.sha256(enc).hexdigest(),banks=[b['path'] for b in banks if not b['page']],draws=draws,pages=pages,stats=stats,leaves=list(leaf_ids))
    (tmp/'manifest.json').write_text(json.dumps(manifest,separators=(',',':')),encoding='utf8')
    (tmp/'banks.json').write_text(json.dumps(banks))
    print(school,stats,flush=True)
if __name__=='__main__':
    for school in sys.argv[1:] or ['hanasakigawa','haneoka','tsukinomori']:pack(school)
