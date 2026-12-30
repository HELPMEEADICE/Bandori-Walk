"""From the project root: python -B tools/z17/run.py post [--dump] [--baseline]"""
import argparse,os,subprocess as sp,json,concurrent.futures as cf
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument('tag')
p.add_argument('--dump',action='store_true')
p.add_argument('--baseline',action='store_true')
p.add_argument('--views',action='store_true')
a=p.parse_args()
assert a.tag.isidentifier()
base=Path('.work/z17').resolve()
d=base/a.tag
d.mkdir(exist_ok=True,parents=True)
env=dict(os.environ,APPDATA=str(base),LOCALAPPDATA=str(base),TEMP=str(base),TMP=str(base),ZTAG=a.tag)
exe=os.getenv('GODOT_BIN',os.getenv('GODOT_EXE','godot'))
if a.dump or a.views:
 log=d/'engine.log'
 cmd=[exe,'--path','.','--audio-driver','Dummy','--resolution','1280x720','--disable-vsync','--log-file',str(log),'--','--qa','--suite='+('zviews' if a.views else 'z17')]
 if a.baseline:cmd.append('--baseline016')
 sp.run(cmd,env=env,check=True,timeout=500)
 txt=log.read_text('utf8')
 assert 'ERROR:' not in txt and ('VIEWS_DONE' in txt if a.views else txt.count('DUMP ')==3)
 if a.views:quit()
sp.run(['rustc','--edition','2021','-O','tools/z17/scan.rs','-o',str(d/'scan.exe')],env=env,check=True)
def check(s):
 assert (d/(s+'.json')).is_file()
 sp.run([str(d/'scan.exe'),str(d/(s+'.bin'))],check=True,env=env)
with cf.ThreadPoolExecutor(3) as pool:list(pool.map(check,['hanasakigawa','haneoka','tsukinomori']))
