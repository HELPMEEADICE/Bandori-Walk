from pathlib import Path
import os,subprocess,json,statistics
d=Path('.work/z17').resolve()
samples=[]
for tag in ['warm','base','patched','patched2','base2']:
 folder=Path('reports/perf016')/('z17_'+tag)
 folder.mkdir(exist_ok=True)
 env=dict(os.environ,APPDATA=str(d),LOCALAPPDATA=str(d),TEMP=str(d),TMP=str(d),P16_TAG=folder.name)
 cmd=[os.getenv('GODOT_BIN',os.getenv('GODOT_EXE','godot')),'--path','.','--audio-driver','Dummy','--resolution','1280x720','--disable-vsync','--log-file',str(folder.resolve()/'engine.log'),'--','--qa','--suite=perf016','--first']
 if tag.startswith('base'):cmd.append('--baseline016')
 subprocess.run(cmd,env=env,timeout=130,check=True)
 log=(folder/'engine.log').read_text('utf8')
 assert 'ERROR:' not in log and 'P16_DONE' in log
 data=json.loads((folder/'data.json').read_bytes())
 view=data['views'][0];dt=[x[0] for x in view['frames']]
 samples.append(dict(tag=tag,mean_ms=statistics.mean(dt),median_ms=statistics.median(dt),p95_ms=sorted(dt)[int(.95*len(dt))],gpu_ms=statistics.mean(x[2] for x in view['frames']),memory=view['memory']))
 print(samples[-1],flush=True)
 Path('reports/z17/perf.json').write_text(json.dumps(samples,indent=2))
