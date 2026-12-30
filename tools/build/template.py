"""Acquire only the missing Linux release template in the local workspace."""
from pathlib import Path
import hashlib,zipfile,shutil,time
P=Path(__file__).resolve().parents[2]
cache=P/'.work/templates'; cache.mkdir(exist_ok=True,parents=True)
version="4.7.2-stable"
file=f'Godot_v{version}_export_templates.tpz'
sha='f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011'
tpz=cache/file
size=1281349702
url=f'https://github.com/godotengine/godot-builds/releases/download/{version}/{file}'
mirror='https://downloads.godotengine.org/?version=4.7.2&flavor=stable&slug=export_templates.tpz&platform=templates'
def download():
    import requests
    for i in range(6):
        n=tpz.stat().st_size if tpz.is_file() else 0
        if n==size:break
        try:
            with requests.get([url,mirror][i%2],timeout=(20,90),stream=True,headers={'Range':f'bytes={n}-'} if n else {}) as r:
                print(r.status_code,r.headers.get('Content-Length'),r.headers.get('Content-Range'),flush=True)
                r.raise_for_status()
                if r.status_code==206:assert r.headers.get('Content-Range','').startswith(f'bytes {n}-')
                else:n=0
                with tpz.open('ab' if n else 'wb') as f:
                    for d in r.iter_content(2**20):
                        f.write(d);n+=len(d)
                        if n%33554432<2**20:print(n,flush=True)
        except Exception as e:
            print(type(e).__name__,str(e)[:125],flush=True)
            time.sleep(1.5)
    assert tpz.stat().st_size==size
if __name__=='__main__':
    if not tpz.exists() or tpz.stat().st_size!=size:download()
    with tpz.open('rb') as f:assert hashlib.file_digest(f,'sha256').hexdigest()==sha
    with zipfile.ZipFile(tpz) as z:
        for n in ('linux_release.x86_64','linux_debug.x86_64','version.txt'):
            with z.open('templates/'+n) as src, (cache/n).open('wb') as tar:shutil.copyfileobj(src,tar)
    print('Hash verified, extracted x86_64 templates to',cache)
