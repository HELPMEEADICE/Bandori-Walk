"""Recompute frame statistics and encode only the frames of this run."""
import csv, hashlib, json, subprocess, re, sys
from pathlib import Path
import numpy as np
P=Path('reports/motion015')
def measure(values):
    data=np.asarray([float(v) for v in values if float(v)>=0])
    assert np.isfinite(data).all()
    if not data.size:return None
    return dict(n=len(data),p50=float(np.median(data)),p95=float(np.percentile(data,95)),peak=float(data.max()))
def metrics(rows):
    return dict(frames=len(rows),edges=sum(float(x['touch'])!=0 for x in rows),
        search_us=measure(x['search_us'] for x in rows if int(x['search_us'])),
        slide_mm_per_tick=measure(x[k] for x in rows for k in ('Lslide_mm','Rslide_mm')),
        below_mm=measure(x[k] for x in rows if int(x['grounded']) for k in ('Lbelow_mm','Rbelow_mm')),
        max_local_deg_per_tick=measure(x['rotation_deg'] for x in rows))
rows=list(csv.DictReader((P/'tour.csv').open(encoding='utf-8')))
run=json.loads((P/'tour.json').read_bytes())
route=json.loads((P/'route.json').read_bytes())
assert len(rows)==run['frames'] and not run['failures'] and [int(r['tick']) for r in rows]==list(range(len(rows)))
summary={'all':metrics(rows)}
for phase in sorted(set(x['stage'] for x in rows)):
    summary[phase]=metrics([x for x in rows if x['stage']==phase])
summary['moving']=metrics([x for x in rows if float(x['speed'])>.18 and int(x['grounded'])])
for path in P.glob('*.png'):assert path.stat().st_size>0
languages={}
for file in sorted(Path('localization').glob('*.po')):
    pairs=re.findall(r'^msgid "(.+)"\nmsgstr "(.*)"',file.read_text(encoding='utf-8'),re.M)
    assert len(dict(pairs))==len(pairs)
    languages[file.stem]=dict(pairs)
for k,d in languages.items():
    assert d.keys()==languages['en'].keys()
    assert all(v for v in d.values())
    for key,v in d.items():
        assert sorted(re.findall(r'{[^}]+}',v))==sorted(re.findall(r'{[^}]+}',languages['en'][key]))
summary['localization']={k:len(d) for k,d in languages.items()}
(P/'metrics.json').write_text(json.dumps(summary,indent=2))
for k in ('all','moving','walk','sprint','reverse','stairs','ride'):print(k,summary[k])
if '--video' in sys.argv:
    def call(cmd):subprocess.run(cmd,check=True)
    video=P/'campus.mp4'
    call(['ffmpeg.exe','-hide_banner','-loglevel','error','-y','-framerate','30','-start_number','1','-i','.work/motion015/movie/%05d.jpg','-frames:v',str(route['images']),'-an','-c:v','libx264','-preset','fast','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart',video])
    stream=json.loads(subprocess.check_output(['ffprobe.exe','-v','error','-show_entries','stream=duration,width,height,codec_name,nb_frames','-of','json',video]))['streams'][0]
    assert int(stream['nb_frames'])==route['images']
    stream['sha256']=hashlib.sha256(video.read_bytes()).hexdigest()
    (P/'video.json').write_text(json.dumps(stream,indent=2))
    call(['ffmpeg.exe','-loglevel','error','-y','-i',video,'-vf','fps=1,scale=256:144,tile=5x7','-frames:v','1','.work/motion015/finalfilm.jpg'])
    print(stream)
