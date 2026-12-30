"""Fail closed for any oversized file, damaged block, missing dependency or cycle."""
from pathlib import Path
import gzip, hashlib, json, sys

def expand(root,main):
    packs=dict(main)
    for p in main.values():
        if not p.get('catalog'):continue
        data=bytearray()
        for h,b,size,gz in p['chunks']:
            raw=(root/'blocks'/h).read_bytes()
            if hashlib.sha256(raw).hexdigest()!=h:raise ValueError(h)
            data.extend(gzip.decompress(raw) if gz else raw)
        if hashlib.sha256(data).hexdigest()!=p['hash']:raise ValueError('catalog')
        catalog=json.loads(data)
        for k,v in catalog['packages'].items():
            if k in packs or v['school']!=p['school']:raise ValueError(k)
            packs[k]=v
        for building,floors in catalog['buildings'].items():
            for floor,rooms in floors.items():
                for room,keys in rooms.items():
                    for k in keys:
                        if packs[k]['room']!=[building,floor,room]:raise ValueError(k)
    return packs

def verify(root):
    sizes={}
    for p in root.rglob('*'):
        if p.is_file():
            size=p.stat().st_size
            if size>=25_000_000:
                raise ValueError(f'{p}: {size} bytes')
            sizes[p]=size
    packs=expand(root,json.loads((root/'manifest.json').read_bytes())['packages'])
    active,done=set(),set()
    def visit(k):
        if k in done:return
        if k in active:raise ValueError('cycle '+k)
        active.add(k)
        v=packs[k]
        for parent in v['dependencies']:visit(parent)
        payload=hashlib.sha256()
        n=0
        for h,b,length,gz in v['chunks']:
            block=(root/'blocks'/h).read_bytes()
            if len(block)!=b or hashlib.sha256(block).hexdigest()!=h:raise ValueError(h)
            raw=gzip.decompress(block) if gz else block
            if len(raw)!=length:raise ValueError(k)
            payload.update(raw)
            n+=length
        if payload.hexdigest()!=v['hash'] or v['bytes']!=n:raise ValueError(k)
        end=0
        for path,start,size in v['files']:
            if start!=end or '..' in path.split('/') or path.startswith('/'):raise ValueError(path)
            end+=size
        if end!=n:raise ValueError(k)
        active.remove(k)
        done.add(k)
    for k in ['boot','wasm','hanasakigawa','haneoka','tsukinomori','motion',*packs]:visit(k)
    print(json.dumps(dict(files=len(sizes),packages=len(packs),maximum=max(sizes.values()),bytes=sum(sizes.values()))))

if __name__=='__main__':verify(Path(sys.argv[1] if len(sys.argv)>1 else 'dist/web'))
