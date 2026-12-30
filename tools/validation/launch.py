"""Coordinate an opt-in Godot run, sampling actual process counters outside the engine."""
import argparse,json,os,shutil,subprocess,sys,time,datetime
from pathlib import Path
import psutil
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sources import P,GODOT,dump
parser=argparse.ArgumentParser()
parser.add_argument('tag')
parser.add_argument('--binary',type=Path)
parser.add_argument('--resolution',default='1280x720')
parser.add_argument('--cycles',type=int,default=1)
parser.add_argument('--suite',default='smoke')
parser.add_argument('--timeout',default=900,type=int)
parser.add_argument('--options',nargs='*',default=[])
parser.add_argument('--debug',action='store_true')
parser.add_argument('--quiet',action='store_true')
parser.add_argument('--headless',action='store_true')
parser.add_argument('--live-audio',action='store_true')
args,other=parser.parse_known_args()
assert args.tag.isidentifier()
tag=args.tag
work=P/'.work/logs'
work.mkdir(exist_ok=True,parents=True)
log=work/(tag+'.log')
history=P/'reports/runtime'
history.mkdir(exist_ok=True,parents=True)
binary=(args.binary or GODOT).resolve()
cwd=binary.parent if args.binary else P
platform=sys.platform
user=(Path(os.environ['APPDATA']) if platform=='win32' else Path(os.environ.get('XDG_DATA_HOME',Path.home()/'.local/share')))/'BandoriWalk/validation'/tag
if args.binary and '--portable-qa' in other:
    user=cwd/'validation'/tag
cli=[str(binary)]
if not args.binary:cli+=['--path',str(P)]
if args.debug:cli+=['--debug']
cli+=['--log-file',str(work/(tag+'_godot.log')),'--resolution',args.resolution,'--disable-vsync']
if not args.live_audio:cli+=['--audio-driver','Dummy']
if args.headless:cli+=['--headless']
else:cli+=['--rendering-driver','vulkan']
cli+=['--','--smoke' if args.suite=='smoke' else '--qa','--tag='+tag,'--cycles='+str(args.cycles),'--suite='+args.suite]+other
start=time.monotonic()
epoch=time.time()
samples=[]
with log.open('wb') as f:
    p=subprocess.Popen(cli,cwd=cwd,stdout=f,stderr=subprocess.STDOUT)
    process=psutil.Process(p.pid)
    while p.poll() is None:
        if time.monotonic()-start>args.timeout:
            for child in process.children(recursive=True):child.terminate()
            p.terminate();p.wait()
            raise TimeoutError(tag+' exceeded limit')
        try:
            memories=[q.memory_info() for q in [process]+process.children(recursive=True) if q.is_running()]
            samples.append([round(time.monotonic()-start,3),round(sum(v.rss for v in memories)/1048576,3),round(sum(getattr(v,'private',v.vms) for v in memories)/1048576,3)])
        except psutil.Error:pass
        time.sleep(.2)
text=log.read_text(encoding='utf8',errors='replace')
gd=work/(tag+'_godot.log')
if gd.exists() and gd.stat().st_mtime>=epoch-.5:text+='\n'+gd.read_text(encoding='utf8',errors='replace')
problems=list(dict.fromkeys(line[:300] for line in text.splitlines() if 'ERROR:' in line or 'SCRIPT ERROR' in line or 'SMOKE_FAIL' in line or 'Shader compilation failed' in line))
warnings=list(dict.fromkeys(line[:300] for line in text.splitlines() if 'WARNING:' in line))
meta=dict(run=tag,time_utc=datetime.datetime.fromtimestamp(epoch,datetime.timezone.utc).isoformat(),exit=p.returncode,command=cli,wall_s=round(time.monotonic()-start,3),peak_rss_mib=max((r[1] for r in samples),default=0),peak_private_mib=max((r[2] for r in samples),default=0),problems=problems,warnings=warnings,columns=['seconds','working_set_mib','private_commit_mib' if platform=='win32' else 'virtual_mib'])
print(json.dumps(meta,ensure_ascii=False)[:1200],flush=True)
meta['samples']=samples
passed=p.returncode==0 and not problems
if args.suite=='smoke':
    report=user/'smoke.json'
    if report.exists() and report.stat().st_mtime>=epoch-.35:
        runtime=json.loads(report.read_text(encoding='utf8'))
        meta['runtime']=runtime
        passed=passed and len(runtime['records'])==(1 if '--startup-only' in other else 1+args.cycles*3) and not runtime['errors'] and bool(runtime['graphics'])!=args.headless
        print('assertions',runtime['assertions'],'records',len(runtime['records']),'errors',runtime['errors'])
        for shot in user.glob('*.png'):
            if shot.stat().st_mtime<epoch-.35:continue
            folder=P/'screenshots'/tag;folder.mkdir(exist_ok=True,parents=True)
            shutil.copyfile(shot,folder/shot.name)
    else:
        passed=False
        print('No current smoke report',report)
meta['passed']=passed
dump(history/(tag+'.json'),meta)
sys.exit(0 if passed else 1)
