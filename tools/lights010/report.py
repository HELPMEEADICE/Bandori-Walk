"""Compare independent source IDs, runtime observations, graph and frame captures."""
from pathlib import Path
from collections import Counter
import json,zlib,re,hashlib
import numpy as np
from PIL import Image
root=Path(__file__).resolve().parents[2]
out=root/'reports/lights010'
def load(path):return json.loads(path.read_text(encoding='utf8'))
result={}
for school in ['hanasakigawa','haneoka','tsukinomori']:
    folder=root/'assets/schools'/school
    packed=(folder/'campus.bw').read_bytes()
    src=json.loads(zlib.decompress(packed))
    db=load(folder/'electric010.bw')
    qa=load(out/(school+'.sweep.json'))
    assert db['source']==hashlib.sha256(packed).hexdigest()
    ls=db['lights']
    codes={a['circuit'] for a in ls}
    normal={a['circuit'] for a in ls if not a['outdoor'] and a['family']!='exit'}
    wall=set(qa['bindings'].values())
    missing=sorted(i for i in normal if i not in wall and i.rsplit('/',1)[0] not in wall)
    old={a['id'] for a in src['lights']}
    dropped=old-{a['id'] for a in ls}
    classes=Counter(a['family'] for a in ls)
    room_ids={a['uid'] for a in ls}
    door_zones={'/'.join(src['rooms'][a['room']]) for a in src['moving'].values() if a['kind']=='door'}
    slots={a['slot']:a['circuit'] for a in ls}
    assert len(slots)==len(codes)
    grid=np.frombuffer(zlib.decompress((folder/'grid010.bw').read_bytes()),dtype=np.uint8).reshape(30,384,384,3)
    # At sampled emitter origins, compare shader lookup to the database. Only split and
    # non-grouped materials use spatial addresses; count ambiguities conservatively.
    ambiguous=[]
    for a in ls:
        if a['family']=='exit':continue
        x,y,z=np.floor(np.array(a['pos'])+[192,2,224]).astype(int)
        if not (0<=x<384 and 0<=z<384 and 0<=y<30):ambiguous.append(a['id']);continue
        code=grid[y,z,x]
        if int(code[0])+int(code[1])*256!=a['slot']:ambiguous.append(a['id'])
    result[school]=dict(source_lights=len(src['lights']),source_missing=sorted(dropped),records=len(ls),zones=len(room_ids),interior=len({a['uid'] for a in ls if not a['outdoor']}),codes=len(codes),normal=len(normal),missing=missing,door_zone_review=sorted(door_zones-room_ids),types=classes,cars=len(src['lifts'].get('cars',{})),plate_count=len(qa['positions']),device_count=len(qa['bindings']),missed=qa['missed'],floor_review=len(qa['ground_review']),fail=qa['failures'],power_errors=len(qa['power']),grid_review=ambiguous)
    print(school,{k:len(v) if isinstance(v,list) else v for k,v in result[school].items()})
def metrics(filename):
    return {label:dict(median_ms=float(m),p95_ms=float(p),pool=int(n)) for label,m,p,n in re.findall(r'BENCH (\S+) median (\S+) p95 (\S+) active (\d+)',(out/filename).read_text())}
result['performance']={'019':metrics('baseline.log'),'0110':metrics('validation.log')}
result['screen']={}
for label in ['newclub','midnight','newdark','outside','door_open','door_closed','newclosed']:
    rgb=np.array(Image.open(out/(label+'.png')).convert('RGB'))
    result['screen'][label]=round(float((rgb@[.2126,.7152,.0722]).mean()),2)
print(result['screen'])
(out/'coverage.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8')
