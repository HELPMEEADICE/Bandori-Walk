"""Extract uncut takes from Godot Movie Maker. Preserve actual frame order and game audio."""
from pathlib import Path
import json, subprocess, re
ROOT=Path(__file__).resolve().parents[2]
WORK=ROOT/'.work/weather'
OUT=ROOT/'reports/weather'
source=WORK/'take.avi'
events=(WORK/'record.out').read_text(encoding='utf8')
shots={name:int(n) for name,n in re.findall(r'^TAKE (\w+) (\d+)',events,re.M)}
ends={name:int(n) for name,n in re.findall(r'^END_TAKE (\w+) (\d+)',events,re.M)}
assert len(shots)==len(ends)==4
meta={}
for name,start in shots.items():
    length=ends[name]-start
    video=OUT/(name+'.mp4')
    subprocess.run(['ffmpeg','-v','error','-y','-ss',str(start/24),'-i',source,'-t',str(length/24),
        '-c:v','libx264','-threads','6','-preset','veryfast','-crf','16','-pix_fmt','yuv420p',
        '-c:a','aac','-b:a','192k','-movflags','+faststart',video],check=True)
    streams=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',video]))['streams']
    assert streams[1]['codec_type']=='audio' and int(streams[0]['nb_frames'])==length
    meta[name]=dict(start=start,frames=length,seconds=length/24,width=streams[0]['width'],height=streams[0]['height'],audio=streams[1]['codec_name'])
    subprocess.run(['ffmpeg','-v','error','-y','-i',video,'-vf',
        f"select=not(mod(n\\,{length//12})),scale=400:-2,tile=3x4",'-frames:v','1','-q:v','2',WORK/(name+'.jpg')],check=True)
    print(name,meta[name],flush=True)
(OUT/'media.json').write_text(json.dumps(meta,indent=2))
