"""Cross-check the cold trace against the deployed manifest, without using the packer."""
from pathlib import Path
import json, hashlib, re
from collections import defaultdict

out=Path('reports/web012')
site=Path('dist/web')
def read(name):
    return json.loads((out/(name+'.json')).read_bytes())
trace=read('reuse-cold-tour')
warm=read('reuse-offline-probe')
vrm=read('reuse-vrm')
touch=read('reuse-edge-touch')
mt=read('reuse-edge-mt-probe')
manifest=(site/'manifest.json').read_bytes()
from check import expand
m=expand(site,json.loads(manifest)['packages'])
owner=defaultdict(set)
for k,v in m.items():
    for h,*_ in v['chunks']:
        owner[h].add(k)
    for filename,*_ in v['files']:
        assert not filename.lower().endswith(('.vrm','.pck')) and not filename.startswith('assets/audio/music/')
first=trace['gates'][0]
requests=[row[0] for row in trace['waterfall'] if row[1]<first['ms'] and re.fullmatch('[0-9a-f]{64}',row[0])]
assert requests and all(owner[h] for h in requests)
def allowed(key):
    return key not in ('wasm-mt','motion') and all(s not in key for s in ['haneoka','tsukinomori'])
assert all(any(allowed(k) for k in owner[h]) for h in requests)
assert all(h in requests for k in ['boot','wasm','hanasakigawa/world'] for h,*_ in m[k]['chunks'])
assert [g['school'] for g in trace['gates']]==['HANASAKIGAWA','HANEOKA','TSUKINOMORI','HANASAKIGAWA']
for t in [trace,warm,vrm,touch,mt]:
    assert all(t['probes'][k]>0 for k in ['adapter','device','draw','submit'])
    assert not t['pageErrors']
    assert not any('GPUValidationError' in e or 'SCRIPT ERROR' in e for e in t['errors'])
assert mt['isolated'] and mt['locked']
assert max(v[7] for v in touch['samples'])>=2
assert warm['gates'][0]['network']==0 and warm['samples'][-1][4]<5.38
assert len({s[2] for s in vrm['motion'] if s[2]>=0})>=2
assert all(h in {e[0] for e in vrm['waterfall']} for h,*_ in m['motion']['chunks'])
files=[p for p in site.rglob('*') if p.is_file()]
assert max(p.stat().st_size for p in files)<25000000
assert {p.name for p in (site/'blocks').iterdir()}==set(owner)
audit=dict(manifestSha256=hashlib.sha256(manifest).hexdigest(),files=len(files),packages=len(m),
           blockCount=len(owner),firstRequests=len(requests),firstGate=first,offline=warm['gates'][0],
           switchSequence=[g['school'] for g in trace['gates']],touchContacts=max(v[7] for v in touch['samples']),
           peakGpuProcessPrivate=max(row[1] for row in trace['gpuProcessPrivateBytes']))
def check_route(name,cycles):
    route=read(name)
    points=route['visits']
    expected={'M2-360.window':[-13.16,3.6,-19.32],'Gym_court':[-58.54,0,-67.02],'gate':[0,0,5.38]}
    assert [p['id'] for p in points]==list(expected)*cycles
    assert all(s[9]==0 for s in route['residency'])
    assert not route['pageErrors'] and not any('SCRIPT ERROR' in x or 'GPUValidationError' in x for x in route['errors'])
    assert all(route['probes'][k]>0 for k in ['adapter','device','draw','submit','freed'])
    for p in points:
        xyz=p['sample'][2:5]
        assert sum((a-b)**2 for a,b in zip(xyz,expected[p['id']]))<1.5
        assert p['allocator'][1]>0 and p['allocator'][2]>0
    gates=points[2::3]
    returns=[]
    for p in gates:
        r=p['resources']
        returns.append(dict(zoneBytes=r[2],stagingBytes=r[3],evictions=r[5],restores=r[8],
            allocatorLive=p['allocator'][1],wasm=p['wasm'],video=p['sample'][5],gpuPrivate=p['gpuPrivate'],
            bufferBytes=p['probes']['allocated']-p['probes']['released'],hits=p['stats']['hits'],network=p['stats']['network']))
    for a,b in zip(returns,returns[1:]):
        assert b['evictions']>a['evictions'] and b['restores']>a['restores'] and b['hits']>a['hits']
    return returns

audit['defaultReturns']=check_route('reuse-cold-cachewalk',2)
audit['compactReturns']=check_route('reuse-edge-compact-cachewalk',5)
network=read('reuse-network')
assert network['concurrent']==['AbortError',network['bytes'],1,0]
assert network['optionalOffline']==['NetworkError',0]
assert warm['stats']['retries']==0
assert all((site/f).read_bytes()==(Path('tools/web')/f).read_bytes() for f in ['manager.js','index.html','main.js'])
(out/'reuse-audit.json').write_text(json.dumps(audit,indent=2),'utf8')
print('Audit passed',len(files),'files, 21 visits, cold bytes',first['network'])
