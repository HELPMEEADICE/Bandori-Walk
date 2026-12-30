"""Package both local releases and verify every extracted byte before publishing checksums."""
import hashlib, json, shutil, tarfile, zipfile, concurrent.futures
from pathlib import Path
import zstandard
P=Path(__file__).resolve().parents[2]
import re
VERSION=re.search(r'^config/version="([0-9.]+)"', (P/'project.godot').read_text(encoding='utf8'),re.M)[1]
TAG=VERSION.replace('.','')
B=P/'builds'/TAG
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def package(platform):
    win=platform=='Windows'
    d=B/platform.lower()
    for p in [P/'README.md',P/'assets/motion/ATTRIBUTION.txt',P/'assets/motion/LICENSE.txt',B.parent/'Godot-LICENSES.txt',*(P/'assets/fonts').glob('OFL*.txt')]:
        shutil.copyfile(p,d/p.name)
    files=[d/('BandoriWalk.exe' if win else 'BandoriWalk.x86_64'),d/'BandoriWalk.pck',d/'README.md',d/'Godot-LICENSES.txt',d/'OFL.txt',d/'OFL-Manrope.txt',d/'ATTRIBUTION.txt',d/'LICENSE.txt']
    outfile=B/(f'BandoriWalk-v{VERSION}-'+platform+'-x86_64'+('.zip' if win else '.tar.zst'))
    destination=P/'.work/verify'/TAG/d.name
    destination.mkdir(parents=True,exist_ok=True)
    if win:
        with zipfile.ZipFile(outfile,'w',zipfile.ZIP_DEFLATED,compresslevel=1) as z:
            for p in files:z.write(p,p.name)
        with zipfile.ZipFile(outfile) as z:
            assert set(z.namelist())==set(p.name for p in files)
            z.extractall(destination)
    else:
        with outfile.open('wb') as fo,zstandard.ZstdCompressor(level=3,threads=3).stream_writer(fo) as z,tarfile.open(fileobj=z,mode='w|') as t:
            for p in files:
                info=t.gettarinfo(str(p),arcname=p.name)
                info.mode=0o755 if p==files[0] else 0o644
                info.uid=info.gid=0
                info.uname=info.gname='root'
                with p.open('rb') as f:t.addfile(info,f)
        with outfile.open('rb') as fi,zstandard.ZstdDecompressor().stream_reader(fi) as z,tarfile.open(fileobj=z,mode='r|') as t:
            for m in t:
                assert m.name in [p.name for p in files] and m.isfile()
                if m.name==files[0].name:assert m.mode==0o755
                with (destination/m.name).open('wb') as fout:shutil.copyfileobj(t.extractfile(m),fout)
    sums={p.name:sha(p) for p in files}
    assert sums=={p.name:sha(destination/p.name) for p in files}
    print(outfile.name,outfile.stat().st_size,'verified',flush=True)
    return {'name':outfile.name,'bytes':outfile.stat().st_size,'sha256':sha(outfile),'unpacked_sha256':sums}
if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(2) as pool:records=list(pool.map(package,['Windows','Linux']))
    (B/'SHA256SUMS.txt').write_text(''.join(r['sha256']+'  '+r['name']+'\n' for r in records),encoding='ascii')
    (P/'reports/runtime').mkdir(parents=True,exist_ok=True)
    (P/f'reports/runtime/packages_{TAG}.json').write_text(json.dumps(records,indent=2),encoding='utf8')
