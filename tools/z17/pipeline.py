"""Post-import check. Only --rebuild rewrites production banks, from a matching source set."""
from pathlib import Path
import subprocess as sp,sys,shutil,os,json,hashlib,argparse
P=Path
p=argparse.ArgumentParser()
p.add_argument('--rebuild',action='store_true')
p.add_argument('--import-banks',action='store_true')
p.add_argument('--views',action='store_true')
args=p.parse_args()
d=P('.work/z17').resolve()
d.mkdir(exist_ok=True,parents=True)
schools=['hanasakigawa','haneoka','tsukinomori']
env=dict(os.environ,APPDATA=str(d),LOCALAPPDATA=str(d),TEMP=str(d),TMP=str(d))
def py(script,*argv):
 sp.run([sys.executable,'-B','tools/z17/'+script+'.py',*argv],check=True)
def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()
old=json.loads(P('reports/z17/summary.json').read_bytes())
if args.import_banks:
 sp.run([sys.executable,'-B','tools/perf016/pack.py'],check=True)
 cmd=[os.getenv('GODOT_BIN',os.getenv('GODOT_EXE','godot')),'--headless','--path','.','--log-file',str(d/'import.log'),'--script','tools/perf016/compile.gd','--',*schools]
 sp.run(cmd,check=True,env=env,timeout=1200)
 assert 'ERROR:' not in (d/'import.log').read_text('utf8')
if args.rebuild:
 # Recipes keyed by original Batch numbers must not silently bind to new geometry.
 expected=json.loads(P('tools/z17/sources.json').read_bytes())
 for s in schools:
  if digest(P('assets/schools')/s/'stream.bw')!=expected[s]:
   raise SystemExit('Remap inspected joints first: '+s)
 py('run','source','--dump','--baseline')
 for s in schools:
  for ext in ('.bin','.json','.bin.hits'):shutil.copyfile(d/'source'/(s+ext),d/(s+ext))
 for tool in ['repair','slivers','interfaces','pier','sills','facade','lod']:py(tool)
 cmd=[os.getenv('GODOT_BIN',os.getenv('GODOT_EXE','godot')),'--headless','--path','.','--log-file',str(d/'compile.log'),'--script','tools/z17/compile.gd']
 sp.run(cmd,check=True,env=env,timeout=300)
 log=(d/'compile.log').read_text('utf8')
 assert 'ERROR:' not in log and log.count('PATCHED ')==3
py('run','rescan','--dump')
shutil.copyfile(d/'rescan/scan.exe',d/'scan.exe')
py('test_scan')
py('verify_caps','rescan')
py('verify_facade','rescan')
failed=[]
import stats
stats.root=d/'rescan'
for s in schools:
 a,m,x=stats.load(s)
 priority=int(((x['cos']>0)&(x['gap']<=.00002)&(x['area']>.0001)).sum())
 if priority>old[s]['after']['priority'] or int(x['exact'].sum())>old[s]['after']['identical'] or len(a)!=old[s]['objects']:
  failed.append((s,priority,len(a)))
 print(s,priority,len(a))
if failed:raise SystemExit('Review changes against retained baseline: '+str(failed))
if args.rebuild:py('report','--tag','rescan','--publish','--limit','0')
if args.views:
 py('run','before','--views','--baseline')
 py('run','last','--views')
 py('visual','last')
