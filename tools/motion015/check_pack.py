"""Godot 4.7.2 unencrypted PCK v4, no embedded executable."""
import struct, json
from pathlib import Path

def check(pack):
    with pack.open('rb') as f:
        magic,version,major,minor,patch,flags,base,directory=struct.unpack('<4s5I2Q',f.read(40))
        assert magic==b'GDPC' and version==4 and not flags&1
        f.seek(directory)
        files=[]
        def number():return struct.unpack('<I',f.read(4))[0]
        for i in range(number()):
            name=f.read(number()).rstrip(b'\0').decode('utf-8')
            files.append(name)
            f.read(36)
    vrm=[x for x in files if x.lower().endswith('.vrm')]
    assert not vrm and not any(x.startswith(('contrib/','.work/','reports/')) for x in files)
    for name in ['catalog.json','db.mm','search.mm','LICENSE.txt','ATTRIBUTION.txt']:
        assert 'assets/motion/'+name in files
    return dict(path=pack.as_posix(),engine=[major,minor,patch],files=len(files),vrm=vrm,
                motion=[x for x in files if x.startswith('assets/motion/')])

if __name__=='__main__':
    packs=[check(Path('builds')/os/'BandoriWalk.pck') for os in ['windows','linux']]
    print(json.dumps(packs,indent=2))
    Path('reports/motion015/packages.json').write_text(json.dumps(packs,indent=2))
