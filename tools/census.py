"""Catalog files offline, stream large inventories, rehash sources when changed."""
from sources import *
from collections import Counter
from datetime import datetime,timezone
from concurrent.futures import ThreadPoolExecutor
from itertools import islice
def visit(k):
    for d,ds,files in os.walk(root(k),followlinks=False):
        d=Path(d)
        ds[:]=sorted(n for n in ds if n not in ('.git','.venv','__pycache__','node_modules') and (d/n).resolve()!=P)
        for n in sorted(files):
            f=d/n
            if not f.is_symlink() and f.is_file():yield f
def run(k):
    a=root(k);print(k,a,flush=True)
    fp=P/'reports/raw'/(k+'_files.jsonl')
    fp.parent.mkdir(exist_ok=True,parents=True)
    old={}
    if fp.exists() and '--rehash' not in sys.argv:
        with fp.open(encoding='utf-8') as stream:
            for line in stream:
                r=json.loads(line);old[r['path']]=r
    def record(f):
        s=f.stat();key=f.relative_to(a).as_posix()
        st=old.get(key)
        if st and st['size']==s.st_size and st['mtime_ns']==s.st_mtime_ns:return st
        return {'path':key,'size':s.st_size,'mtime_ns':s.st_mtime_ns,'utc':datetime.fromtimestamp(s.st_mtime,tz=timezone.utc).isoformat(),'sha256':sha(f)}
    c=Counter();vol=Counter();pick=[];features={};exts={'.blend','.blend1','.glb','.gltf','.fbx','.obj','.usdz','.usd','.usdc','.usda','.dae'}
    temp=fp.with_suffix('.tmp')
    with temp.open('w',encoding='utf-8') as of,ThreadPoolExecutor(3) as ex:
        for r in ex.map(record,visit(k),buffersize=32):
            f=r['path'];ext=Path(f).suffix.lower()
            c[ext]+=1;vol[ext]+=r['size']
            if ext in exts:pick.append(r)
            if f.split('/')[-1] in ['PROJECT_STATE.md','ASSET_MANIFEST.json','AGENTS.md','KNOWN_ISSUES.md','TASKS.json','NEXT_ACTIONS.md','QUALITY_REPORT.md','README.md'] and '/' not in f:features[f]=r['sha256']
            of.write(json.dumps(r,ensure_ascii=False)+'\n')
    temp.replace(fp)
    src=blend(k)
    data=dict(root=a.as_posix(),release=SCHOOLS[k][1],chosen=src.relative_to(a).as_posix(),sha256=sha(src),packed=blend(k,True).relative_to(a).as_posix(),scope='All files except .git, .venv, Python caches, node_modules, symlinks, this game tree. No reference media used in game.',files=c.total(),bytes=sum(vol.values()),ext=c,bytes_by_ext=vol,docs=features,models=pick,inventory=fp.relative_to(P).as_posix())
    dump(P/'reports/upstream'/(k+'.json'),data)
    print(k,c.total(),sum(vol.values()),'model formats',{x:c[x] for x in exts if c[x]},flush=True)
if __name__=='__main__':
    for k in SCHOOLS:run(k)
