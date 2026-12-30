"""Record native surface 0 thresholds for the diagnostic overlay only."""
from repair import *
for s in ['hanasakigawa','haneoka','tsukinomori']:
 src=Path('.work/p16')/s
 dst=root/s
 banks=json.loads((src/'banks.json').read_bytes())
 manifest=json.loads((src/'manifest.json').read_bytes())
 patched={r[0] for r in json.loads((dst/'patches.json').read_bytes())}
 levels={}
 for b,bank in enumerate(banks):
  rows=next(p['rows'] for p in manifest['pages'] if p['path']==bank['path']) if bank['page'] else manifest['draws']
  with ((dst if b in patched else src)/f'{b:04d}.stream').open('rb') as f:
   mapping={}
   for j,g in rows:
    if j>=0:mapping.setdefault(g[0],[]).append(j)
   for i in range(bank['count']):
    mesh=read(f)
    values=[struct.unpack('<f',struct.pack('<I',d))[0] for d,_ in mesh[0][2][1:5]]
    if values:
     for j in mapping.get(i+bank['base'],[]):levels['Batch'+str(j)]=(values+[1e12]*4)[:4]
 folder=Path('assets/schools')/s
 (folder/'lod_review.bw').write_text(json.dumps(levels,separators=(',',':')))
 print(s,len(levels))
