"""Optional local Linux QA. Download checked binaries into an ignored directory.
No host install, service, VM registration, bridged interfaces or system changes.
MSYS2 uses the machine's existing local package catalogue, read-only.
"""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import argparse,hashlib,io,json,lzma,os,re,shutil,subprocess,sys,tarfile,time
import requests
P=Path(__file__).resolve().parents[2]
D=P/'.work/linux_qa'
D.mkdir(exist_ok=True,parents=True)
BASE='https://deb.debian.org/debian/'
DIST=BASE+'dists/bookworm/'
MSYS=Path(os.environ.get('MSYS_ROOT','C:/msys64'))
def checksum(path):
    with path.open('rb') as src:return hashlib.file_digest(src,'sha256').hexdigest()
def obtain(url,name,digest=None):
    path=D/'downloads'/name
    path.parent.mkdir(exist_ok=True,parents=True)
    if path.is_file() and (not digest or checksum(path)==digest):return path
    for attempt in range(3):
        try:
            partial=path.with_suffix(path.suffix+'.partial')
            with requests.get(url,timeout=(10,65),stream=True) as res:
                res.raise_for_status()
                with partial.open('wb') as out:
                    for b in res.iter_content(2**20):out.write(b)
            if digest and checksum(partial)!=digest:raise RuntimeError('Unexpected digest: '+url)
            partial.replace(path)
            return path
        except Exception as exc:
            if attempt==2: raise
            print(str(exc)[:160],flush=True)
            time.sleep(1+attempt)
def qemu():
    names=subprocess.check_output([str(MSYS/'usr/bin/pacman.exe'),'-Sp','--print-format','%n|%l|%h|%s','mingw-w64-ucrt-x86_64-qemu']).decode().splitlines()
    items=[]
    for line in names:
        name,url,digest,size=line.split('|')
        if name.endswith(('qemu-guest-agent','qemu-image-util')):continue
        if not url.startswith('https://mirror.msys2.org/mingw/ucrt64/'):raise RuntimeError(url)
        url=url.replace('mirror.msys2.org','repo.msys2.org')
        items.append((url,url.split('/')[-1],digest))
    items.reverse()
    print('checked emulation dependencies',len(items),flush=True)
    def unpack(spec):
        try:
            pkg=obtain(*spec)
            with tarfile.open(pkg,'r|zst') as tf:
                for member in tf:
                    if not member.isfile():continue
                    n=member.name
                    if not (n=='ucrt64/bin/qemu-system-x86_64.exe' or
                        n.startswith('ucrt64/bin/') and n.endswith('.dll') or
                        n.startswith('ucrt64/share/qemu/') or
                        n.startswith('ucrt64/lib/qemu/') and n.endswith('.dll')):continue
                    dst=(D/'env'/n).resolve()
                    if not dst.is_relative_to((D/'env').resolve()):raise RuntimeError('unexpected package path')
                    dst.parent.mkdir(exist_ok=True,parents=True)
                    with tf.extractfile(member) as f,dst.open('wb') as out:shutil.copyfileobj(f,out)
        except Exception as exc:
            print('QEMU optional dependency unavailable',spec[1],str(exc)[:125],flush=True)
            return
    with ThreadPoolExecutor(6) as pool:list(pool.map(unpack,items))
    (D/'qemu_sources.json').write_text(json.dumps(items,indent=2))
    exe=D/'env/ucrt64/bin/qemu-system-x86_64.exe'
    assert exe.exists()
    print('emulator',exe,flush=True)
def debian():
    base=DIST+'main/installer-amd64/current/images/'
    digest_file=obtain(base+'SHA256SUMS','SHA256SUMS')
    paths={p.removeprefix('./'):s for s,p in (s.split(maxsplit=1) for s in digest_file.read_text().splitlines() if s.strip())}
    f='netboot/debian-installer/amd64/linux'
    kernel=obtain(base+f,'vmlinuz',paths[f])
    release=obtain(DIST+'Release','Release')
    sub='main/binary-amd64/Packages.xz'
    digest=re.search(r'(?m)^ ([0-9a-f]{64})\s+\d+\s+'+sub+r'$',release.read_text('utf8')).group(1)
    pkgs=obtain(DIST+sub,'Packages.xz',digest)
    wanted={'busybox-static','libc6','libstdc++6','libgcc-s1','libatomic1','libfontconfig1','libfreetype6','libbz2-1.0','libpng16-16','libbrotli1','libexpat1','zlib1g','libzstd1','libpcre2-32-0','libuuid1','libffi8','libdbus-1-3','libsystemd0','liblzma5','liblz4-1','libgcrypt20','libgpg-error0','libcap2'}
    deps=[]
    for raw in lzma.open(pkgs).read().decode('utf8').split('\n\n'):
        name=raw.split('\n',1)[0].removeprefix('Package: ')
        if name not in wanted:continue
        item=dict(s.split(': ',1) for s in raw.splitlines() if ': ' in s and not s.startswith(' '))
        deps.append((BASE+item['Filename'],name+'.deb',item['SHA256']))
        wanted.remove(name)
    assert not wanted,wanted
    with ThreadPoolExecutor(5) as pool:list(pool.map(lambda row:obtain(*row),deps))
    print('kernel',kernel,'guest packages',len(deps),flush=True)
    (D/'linux_sources.json').write_text(json.dumps({'kernel':[base+f,paths[f]],'base':DIST,'packages':deps},indent=2))
if __name__=='__main__':
    if '--debian' in sys.argv:debian()
    if '--qemu' in sys.argv:qemu()
