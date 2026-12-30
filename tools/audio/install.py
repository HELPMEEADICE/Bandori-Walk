"""Install locally edited WAVs as raw Godot resources. Never normalize or trim them on import."""
from pathlib import Path
from shutil import copyfile
import json,hashlib,wave
root=Path(__file__).resolve().parents[2]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
for group,count in [('music',4),('foley',79)]:
    src=root/'contrib'/group/'runtime'
    dst=root/'assets/audio'/group
    dst.mkdir(exist_ok=True,parents=True)
    files=sorted(src.glob('*.wav'))
    assert len(files)==count
    for p in files:
        target=dst/(p.stem+'.bw')
        with wave.open(str(p)) as f:assert f.getsampwidth()==2 and f.getnchannels()==(2 if group=='music' else 1)
        copyfile(p,target)
        assert sha(target)==sha(p)
    if group=='music':copyfile(src/'tracks.json',dst/'tracks.json')
manifest={str(p.relative_to(root)).replace('\\','/'):sha(p) for p in sorted((root/'assets/audio').rglob('*.bw'))}
(root/'reports/audio/assets.json').write_text(json.dumps(manifest,indent=2),encoding='utf8')
print('audio resources',len(manifest))
