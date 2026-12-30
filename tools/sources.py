"""Read-only upstream registration. Never traverse this project via its parent."""
from pathlib import Path
import os, hashlib, time, json, subprocess, sys
P = Path(__file__).resolve().parents[1]
ASSET_ROOT = P.parent.parent
GODOT = Path(os.environ.get('GODOT_EXE',ASSET_ROOT/'Godot/Godot_v4.7.2-stable_win64_console.exe'))
BLENDER = Path(os.environ.get('BLENDER_EXE', 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'))
SCHOOLS = {'hanasakigawa': ('Hanasakigawa','099 Suzukaze','CAM.Hallway'),
           'haneoka': ('Haneoka/Project_Haneoka','0.5.1 Aozora','Gate'),
           'tsukinomori': ('Tsukinomori','R01.14','CAM.Entry')}
def root(k):
    return Path(os.environ.get('BANDORI_'+k.upper(),ASSET_ROOT/SCHOOLS[k][0])).resolve()
def blend(k,packed=False):
    return root(k)/('exports' if packed and k=='haneoka' else 'blender/master')/(k.title()+('_Packed' if packed else '_Master')+'.blend')
def dump(f,data,indent=2):
    f=Path(f);f.parent.mkdir(parents=True,exist_ok=True)
    tmp=f.with_suffix(f.suffix+'.partial')
    tmp.write_text(json.dumps(data,indent=indent,ensure_ascii=False,allow_nan=False),encoding='utf-8')
    tmp.replace(f)
def sha(f):
    with open(f,'rb') as h:return hashlib.file_digest(h,'sha256').hexdigest()
def blender(k,script,*args,packed=False,flag=''):
    src=blend(k,packed)
    assert src.is_file(),src
    logs=P/'.work/logs';logs.mkdir(exist_ok=True,parents=True)
    log=logs/(Path(script).stem+'_'+k+flag+'.log')
    cmd=[str(BLENDER),'-b','--factory-startup','--disable-autoexec','-t','12',str(src),'--python-exit-code','17','-P',str(P/'tools'/script),'--',k,*map(str,args)]
    print('RUN',subprocess.list2cmdline(cmd),flush=True)
    stamp=time.monotonic()
    with open(log,'wb') as stream:
        r=subprocess.run(cmd,stdout=stream,stderr=subprocess.STDOUT,cwd=P,env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',PYTHONUTF8='1'))
    if r.returncode:
        print(log.read_text(encoding='utf-8',errors='replace')[-3500:])
        r.check_returncode()
    print(k,log.name,round(time.monotonic()-stamp,3),'s',flush=True)
