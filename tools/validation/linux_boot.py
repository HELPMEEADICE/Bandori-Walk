"""Ephemeral, offline RAM-only Debian amd64 guest for exported game verification.
No disk device or network interface is added to the guest. Linux boots into a
small cpio image containing the *unmodified* extracted executable and package.
"""
import argparse,datetime,hashlib,json,os,stat,subprocess,struct,sys,textwrap
from linux_environment import *
parser=argparse.ArgumentParser()
parser.add_argument('directory',type=Path)
parser.add_argument('--tag',default='linux_boot')
parser.add_argument('--bank-check',action='store_true')
parser.add_argument('--init-only',action='store_true')
parser.add_argument('--timeout',type=int,default=1500)
args=parser.parse_args()
assert args.tag.isidentifier()
exe=args.directory/'BandoriWalk.x86_64'
pck=args.directory/'BandoriWalk.pck'
assert exe.is_file() and pck.is_file()
def files(path):
    with path.open('rb') as file:
        assert file.read(8)==b'!<arch>\n'
        while (data:=file.read(60)):
            size=int(data[48:58])
            name=data[:16].strip().decode('ascii')
            if not name.startswith('data.tar'):
                file.seek(size+(size&1),1);continue
            with tarfile.open(fileobj=io.BytesIO(file.read(size)),mode='r:*') as tf:
                for item in tf:
                    key=item.name.removeprefix('./')
                    if key=='bin/busybox' or re.fullmatch(r'(?:usr/)?lib(?:64|/x86_64-linux-gnu)/[^/]+\.so(?:\.[^/]*)?',key):
                        if item.isfile():
                            yield key,stat.S_IFREG|0o755,tf.extractfile(item).read()
                        elif item.issym():
                            yield key,stat.S_IFLNK|0o777,item.linkname.encode()
            return
used=set()
def add(file,name,kind,data=b'',major=0,minor=0):
    if name in used:return
    if '/' in name:add(file,name.rsplit('/',1)[0],stat.S_IFDIR|0o755)
    used.add(name)
    n=name.encode()+b'\0'
    length=data.stat().st_size if isinstance(data,Path) else len(data)
    file.write(b'070701'+''.join('%08x'%i for i in (len(used),kind,0,0,2 if stat.S_ISDIR(kind) else 1,1735689600,length,0,0,major,minor,len(n),0)).encode()+n)
    file.write(b'\0'*(-file.tell()%4))
    if isinstance(data,Path):
        with data.open('rb') as src:shutil.copyfileobj(src,file,2**22)
    else:file.write(data)
    file.write(b'\0'*(-file.tell()%4))
archive=D/(args.tag+'.cpio')
guest_args='--verify-banks' if args.bank_check else ''
shell=f"""#!/bin/busybox sh
BB=/bin/busybox
export HOME=/root LC_ALL=C LANG=C LD_LIBRARY_PATH=/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu
export XDG_DATA_HOME=/root/.local/share XDG_CONFIG_HOME=/root/.config XDG_CACHE_HOME=/root/.cache
$BB mount -t proc proc /proc
$BB mount -t sysfs sysfs /sys
$BB mount -t devtmpfs devtmpfs /dev
$BB mkdir -p /dev/shm /dev/pts /root/.local/share/BandoriWalk /tmp /root/.config /root/.cache
$BB mount -t tmpfs tmpfs /dev/shm
$BB mount -t devpts devpts /dev/pts
$BB printf '127.0.0.1 localhost\\n' >/etc/hosts
$BB printf 'root:x:0:0:root:/root:/bin/sh\\n' >/etc/passwd
$BB printf 'root:x:0:\\n' >/etc/group
echo LINUX_QA_BEGIN
$BB uname -a
$BB cat /proc/meminfo | $BB head -4
cd /game
/lib64/ld-linux-x86-64.so.2 --list ./BandoriWalk.x86_64
./BandoriWalk.x86_64 --headless --audio-driver Dummy --fixed-fps 60 --single-threaded-scene -- --smoke --tag=guest {guest_args}
rc=$?
echo GUEST_GAME_EXIT=$rc
echo BW_REPORT_BEGIN
$BB cat /root/.local/share/BandoriWalk/validation/guest/smoke.json
echo
echo BW_REPORT_END
$BB poweroff -f
"""
sources=json.loads((D/'linux_sources.json').read_text())
assert checksum(D/'downloads/vmlinuz')==sources['kernel'][1]
with archive.open('wb') as out:
    for name in ('dev','sys','proc','root','run','tmp','etc','game'):add(out,name,stat.S_IFDIR|0o755)
    add(out,'dev/console',stat.S_IFCHR|0o600,b'',5,1)
    add(out,'dev/null',stat.S_IFCHR|0o666,b'',1,3)
    for url,name,sha in sources['packages']:
        package=D/'downloads'/name
        assert checksum(package)==sha
        for entry in files(package):add(out,*entry)
    add(out,'bin/sh',stat.S_IFLNK|0o777,b'busybox')
    add(out,'etc/fonts/fonts.conf',stat.S_IFREG|0o644,b'<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd"><fontconfig><cachedir>/tmp/fonts</cachedir></fontconfig>')
    add(out,'lib64/ld-linux-x86-64.so.2',stat.S_IFLNK|0o777,b'/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2')
    add(out,'init',stat.S_IFREG|0o755,shell.encode())
    add(out,'game/BandoriWalk.x86_64',stat.S_IFREG|0o755,exe)
    add(out,'game/BandoriWalk.pck',stat.S_IFREG|0o644,pck)
    add(out,'TRAILER!!!',0)
    out.write(b'\0'*(-out.tell()%512))
print('initramfs',len(used),archive.stat().st_size,flush=True)
if args.init_only:sys.exit(0)
where=D/'env/ucrt64'
emu=where/'bin/qemu-system-x86_64.exe'
assert emu.exists()
cmd=[str(emu),'-L','env/ucrt64/share/qemu','-display','none','-serial','stdio','-monitor','none','-nodefaults','-no-reboot','-nic','none','-machine','pc,accel=tcg','-cpu','max','-smp','4','-m','5632','-kernel','downloads/vmlinuz','-initrd',archive.name,'-append','console=ttyS0,115200 quiet loglevel=4 earlyprintk=serial panic=-1 nokaslr random.trust_cpu=on']
start=time.monotonic()
log=P/'.work/logs'/(args.tag+'.log')
env=dict(os.environ,PATH=str(where/'bin')+os.pathsep+str(MSYS/'ucrt64/bin')+os.pathsep+os.environ['PATH'])
with log.open('wb') as dst:
    proc=subprocess.run(cmd,cwd=D,env=env,stdout=dst,stderr=subprocess.STDOUT,timeout=args.timeout)
text=log.read_text('utf8',errors='replace').replace('\r','')
print('emulator exit',proc.returncode,'seconds',round(time.monotonic()-start,3),text[-380:])
report={}
if 'BW_REPORT_BEGIN' in text:
    raw=text.split('BW_REPORT_BEGIN',1)[1].split('BW_REPORT_END',1)[0].strip()
    if raw.startswith('{'):report=json.loads(raw)
fail=[s for s in text.splitlines() if 'ERROR:' in s or 'SMOKE_FAIL' in s]
ok=proc.returncode==0 and 'GUEST_GAME_EXIT=0' in text and not fail and report.get('errors')==[] and len(report.get('records',[]))==4
meta=dict(date=datetime.datetime.now(datetime.timezone.utc).isoformat(),guest='Debian bookworm amd64 RAM-only',graphics=False,bank_check=args.bank_check,host='Windows x86_64',network=False,cmd=cmd,exe_sha256=checksum(exe),pack_sha256=checksum(pck),emulator_return=proc.returncode,passed=ok,errors=fail,guest_log=text.split('BW_REPORT_BEGIN')[0][-12000:],runtime=report)
target=P/'reports/runtime'/(args.tag+'.json')
target.parent.mkdir(exist_ok=True,parents=True)
target.write_text(json.dumps(meta,ensure_ascii=False,indent=2),encoding='utf8')
sys.exit(0 if ok else 2)
