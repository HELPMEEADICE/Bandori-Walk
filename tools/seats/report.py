"""Cross-check runtime cycle records and source object identities independently."""
import csv,json,collections,math
from pathlib import Path
root=Path('reports/seats')
summary={}
with (root/'inventory.csv').open('w',encoding='utf-8-sig',newline='') as file:
    w=csv.writer(file)
    w.writerow('school id source room kind sound x y z fx fy fz height width depth back tilt entry pull lateral held_steps cycle'.split())
    for catalog in sorted(Path('assets/schools').glob('*/seats.bw')):
        school=catalog.parent.name
        records=json.loads(catalog.read_bytes())
        tests=json.loads((root/(school+'.json')).read_bytes())
        raw={r['id']:r for r in json.loads(Path('reports/raw',school,'members.json').read_bytes())}
        assert len(records)==len(tests) and set(tests)=={s['id'] for s in records}
        issues=[]
        for s in records:
            t=tests[s['id']]
            assert s['source'] in raw and raw[s['source']].get('boxes'),s['id']
            if not (.24<s['height']<.60 and abs(math.hypot(*s['f'])-1)<.002 and s['width']>=.19 and s['depth']>=.125):
                issues.append(s['id'])
            if t['pass']:assert t.get('held',0)>=4 and t['entry']
            w.writerow([school,*[s[k] for k in ['id','source','room','kind','sound']],*s['p'],*s['f'],*[s[k] for k in ['height','width','depth','back','tilt']],t['entry'],t['pull'],t.get('lateral'),t.get('held'),t['pass']])
        summary[school]=dict(total=len(tests),passed=sum(t['pass'] for t in tests.values()),source_objects=len(set(s['source'] for s in records)),by_kind=collections.Counter(s['kind'] for s in records),failed=[k for k,v in tests.items() if not v['pass']],geometry_flags=issues)
samples=collections.defaultdict(list)
with (root/'contacts.csv').open(encoding='utf8') as f:
    for row in csv.DictReader(f):samples[row['model']].append(row)
summary['samples']={}
for model,rows in samples.items():
    def maximum(keys):return max(abs(float(r[key])) for r in rows for key in keys)
    summary['samples'][model]=dict(height_m=float(rows[0]['height']),frames=len(rows),sole_proxy_max_mm=maximum(['left_sole_y','right_sole_y'])*1000,ankle_target_max_mm=maximum(['left_ankle_error','right_ankle_error'])*1000,eye_change_per_tick_max_mm=max(abs(float(r['eye_y'])-float(s['eye_y'])) for r,s in zip(rows,rows[1:]))*1000)
(root/'summary.json').write_text(json.dumps(summary,indent=2,ensure_ascii=False),encoding='utf8')
print(summary)
