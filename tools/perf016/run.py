"""Run from project root. Use the same --cache for a warm repeat."""
import argparse,os,pathlib,subprocess,time,psutil,json
P=pathlib.Path
p=argparse.ArgumentParser()
p.add_argument('tag')
p.add_argument('--cache',default='primary')
p.add_argument('--profile',action='store_true')
p.add_argument('--short',action='store_true')
p.add_argument('--first',action='store_true')
p.add_argument('--legacy',action='store_true')
a=p.parse_args()
assert a.tag.isidentifier() and a.cache.isidentifier()
out=P('reports/perf016')/a.tag
if (out/'data.json').exists():raise SystemExit('Use a fresh tag to preserve raw samples')
out.mkdir(exist_ok=True,parents=True)
temp=P('.work/p16').resolve()/a.cache
temp.mkdir(exist_ok=True,parents=True)
env=dict(os.environ,APPDATA=str(temp),LOCALAPPDATA=str(temp),TEMP=str(temp),TMP=str(temp),P16_TAG=a.tag)
exe=os.environ.get('GODOT_EXE','godot')
cmd=[exe,'--path','.','--rendering-driver','vulkan','--audio-driver','Dummy','--resolution','1280x720','--disable-vsync','--log-file',str(out.resolve()/'engine.log')]
if a.profile:cmd+=['--profiling','--gpu-profile']
cmd+=['--','--qa','--suite=perf016']
if a.short:cmd.append('--short')
if a.first:cmd.append('--first')
if a.legacy:cmd.append('--legacy-banks')
if a.tag.startswith('haneoka_'):cmd.append('--haneoka')
start=time.monotonic()
samples=[]
with (out/'console.log').open('wb') as f:
 proc=psutil.Popen(cmd,env=env,stdout=f,stderr=subprocess.STDOUT)
 while proc.poll() is None:
  try:
   m=proc.memory_info()
   samples.append([round(time.monotonic()-start,3),m.rss,m.private,psutil.virtual_memory().available])
  except psutil.NoSuchProcess:break
  if time.monotonic()-start>190:
   proc.kill()
   break
  time.sleep(.1)
(out/'memory.json').write_text(json.dumps(samples))
print(proc.wait(),len(samples))
log=(out/'engine.log').read_text(encoding='utf8')
if 'P16_DONE' not in log or 'SCRIPT ERROR' in log:raise SystemExit(log[-1400:])
