"""Independently verify both Godot 4.7.2 PCK catalogs against the active manifests."""
from pathlib import Path
import struct,json,zlib,hashlib
root=Path('assets/schools')
summary=[]
for os in ('windows','linux'):
    pack=Path('builds')/os/'BandoriWalk.pck'
    with pack.open('rb') as f:
        magic,v,major,minor,patch,flags,base,directory=struct.unpack('<4s5I2Q',f.read(40))
        assert magic==b'GDPC' and v==4 and [major,minor,patch]==[4,7,2]
        f.seek(directory)
        def count():return struct.unpack('<I',f.read(4))[0]
        names=set()
        for _ in range(count()):
            names.add(f.read(count()).rstrip(b'\0').decode())
            f.read(36)
    assert not any(x.lower().endswith(('.vrm','.rdc')) or x.startswith(('contrib/','.work/','tools/','reports/')) for x in names)
    assert {'assets/motion/'+x for x in ('db.mm','search.mm','catalog.json','LICENSE.txt','ATTRIBUTION.txt')}<=names
    checks={}
    for p in root.glob('*/stream.bw'):
        manifest=json.loads(zlib.decompress(p.read_bytes()))
        assert manifest['source']==hashlib.sha256((p.parent/'campus.bw').read_bytes()).hexdigest()
        assert p.as_posix() in names
        expected={path.removeprefix('res://') for path in manifest['banks']+[row['path'] for row in manifest['pages']]}
        actual={name for name in names if name.startswith(p.parent.as_posix()+'/') and name.endswith('.res')}
        assert actual==expected,(len(actual),len(expected),sorted(expected-actual)[:3],sorted(actual-expected)[:3])
        checks[p.parent.name]=len(actual)
    assert len(checks)==3
    summary.append(dict(platform=os,bytes=pack.stat().st_size,files=len(names),banks=checks,vrm=0))
print(summary)
Path('reports/perf016/packages.json').write_text(json.dumps(summary,indent=2))
