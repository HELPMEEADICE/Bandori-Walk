from pathlib import Path
import subprocess,hashlib,shutil,zipfile,json
root=Path('.work/motion015')
repo=root/'bnr'
def git(*args):
    return subprocess.check_output(['git','-C',str(repo),*args]).decode().strip()
if not repo.exists():
    subprocess.check_call(['git','clone','https://github.com/BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset.git',str(repo)])
rev='60c0ef1971398d0e62c036b7ebafa536b1152efe'
archives=[]
for i in [1,2]:
    folder=f'dataset/Bandai-Namco-Research-Motiondataset-{i}'
    digest=git('show',rev+':'+folder+'/data.zip').split('sha256:')[1].split()[0]
    obj=repo/'.git/lfs/objects'/digest[:2]/digest[2:4]/digest
    if not obj.is_file():
        git('lfs','fetch','--include=dataset/*/data.zip','origin',rev)
    assert hashlib.sha256(obj.read_bytes()).hexdigest()==digest
    target=root/str(i)/'data.zip'
    target.parent.mkdir(exist_ok=True)
    shutil.copyfile(obj,target)
    with zipfile.ZipFile(target) as z:
        names=[x for x in z.namelist() if x.endswith(('.bvh','.json')) and '__MACOSX' not in x]
        same=sum((repo/folder/'data'/Path(n).name).read_bytes()==z.read(n) for n in names)
        norm=lambda data:data.replace(b'\r\n',b'\n')
        equivalent=sum(norm((repo/folder/'data'/Path(n).name).read_bytes())==norm(z.read(n)) for n in names)
        print(i,len(names),same,equivalent,names[:2])
        archives.append(dict(archive=str(target),sha256=digest,bytes=obj.stat().st_size,members=len(names),identical=same,lf_equal=equivalent))
Path('reports/motion015/source.json').write_text(json.dumps(dict(head=git('rev-parse','HEAD'),original=rev,archives=archives),indent=2))
