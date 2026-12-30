from pathlib import Path
import os,subprocess,json,statistics,sys
base=Path('.work/z17').resolve()
env=dict(os.environ,APPDATA=str(base),LOCALAPPDATA=str(base),TEMP=str(base),TMP=str(base))
samples=[]
reverse='--reverse' in sys.argv
for tag in (['new2','old2'] if reverse else ['oldbanks','newbanks']):
 folder=Path('reports/z17')/tag
 folder.mkdir(exist_ok=True)
 cmd=[os.getenv('GODOT_BIN',os.getenv('GODOT_EXE','godot')),'--path','.','--audio-driver','Dummy','--resolution','1280x720','--disable-vsync','--log-file',str(folder.resolve()/'engine.log'),'--','--qa','--suite=zbench']
 if tag.startswith('old'):cmd.append('--baseline016')
 subprocess.run(cmd,env=dict(env,ZTAG=tag),timeout=200,check=True)
 log=(folder/'engine.log').read_text('utf8')
 assert 'ERROR:' not in log and 'BENCH_DONE' in log and 'POSE_FAILED' not in log
 data=json.loads((folder/'data.json').read_bytes())
 for v in data['views']:
  dt=[r[0] for r in v['frames']]
  samples.append([tag,v['tag'],round(statistics.mean(dt),3),sorted(dt)[int(.95*len(dt))],round(statistics.mean(r[2] for r in v['frames']),3),round(v['memory'][0]/1048576,1),v['stream'][-1]])
 print(tag,samples[-9:],flush=True)
Path('reports/z17','reverse.json' if reverse else 'bench.json').write_text(json.dumps(samples,indent=1))
