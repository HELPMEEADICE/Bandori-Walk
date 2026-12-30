"""Check actual event timestamps, measured seams and controls independently of the game."""
from pathlib import Path
import json,hashlib,collections
P=Path("reports/audio")
def read(f):return json.loads((P/(f+".json")).read_text(encoding="utf8"))
s=read("session")
m=read("mix")
u=read("ui_actual")
limits=read("limits")['checks']
rare=read("surfaces")
inv=read("inventory")
result={}
def check(k,v):result[k]=bool(v)
summer=read('summer')
check('continuous_s3c',not summer['errors'] and summer['stamps'][-1][3]=='corridor' and summer['stamps'][1][5]>.99 and len({r[7] for r in summer['stamps']})==1)
check('graphics_WASAPI',s['driver']=='WASAPI' and s['rate']==48000 and s['renderer'])
check('recorded',not s['failures'] and not rare['errors'] and m['walk']['seconds']>100)
check('default_mix_range',-18<=m['walk']['LUFS']<=-16 and m['walk']['dBTP']<=-1)
check('loop_seams',len(m['seams']['tracks'])==4 and all(x['identified'] and x['join_40ms_corr']>.99 and abs(x['estimated_gap_frames'])<.1 for x in m['seams']['tracks']))
check('window',all(m['controlled'][w+'_delta_db']>8 for w in ['clear','rain']))
check('edges',not any(limits[k] for k in ('wall','air','idle')))
check('night',limits['night']==[False,True])
check('eaves',all(limits['drip'][:2]))
check('reverb_off',limits['reverb_off']<.001)
check('locations',len(inv['places'])==80)
expected=dict(CLASSROOM='class',STAIRS='stairs',FIELD='field',GYM='gym',HALL='hall',MUSIC='music',ARCADE='eaves',CORRIDOR='corridor',GARDEN='court',COURT='court',ROOF='outside')
for k,z in expected.items():
    points=[r for r in inv['places'] if r[2]=='PLACE_'+k]
    check('location_'+k,len(points)>0 and all(r[3]==z for r in points))
check('large_spaces',len(rare['zones'])==9 and all(expected[r[2]]==r[3] for r in rare['zones']))
check('switches',sum(r[2]=='before_switch' for r in s['stamps'])==2 and all(a[7]==b[7] and abs((b[0]-a[0])-(b[8]-a[8]))<.18 for a,b in zip(s['stamps'],s['stamps'][1:]) if a[2]=='before_switch'))
check('playlist',len(s['modes'])==4 and all((new==-1 and n==0 if mode==4 else new!=old and n==1 and (mode==0 or new==(old+1)%4)) for mode,old,new,n in s['modes']))
samples='asphalt concrete stone tile wood rubber metal soil grass gravel wet puddle'.split()
hits=collections.Counter()
last={}
repeats=[]
for session in [s,read('limits'),rare]:
    last.clear()
    for t,k,z in session['events']:
        if k[:-1] in samples and k[-1].isnumeric():
            mat=k[:-1]
            hits[mat]+=1
            if last.get(mat)==k: repeats.append(k)
            last[mat]=k
check('materials',set(hits)==set(samples))
check('alternates',not repeats)
check('ride_silent_feet',not any(e[2]=='lift' and e[1] in ['walk','land','crouch','run','up','down'] for e in s['events']))
for k in 'walk run crouch jump land up down train wood_door metal_door glass_door handle lock slide switch window_open window_close button lift_open motor ding lift_close'.split():check(k,s['counts'].get(k,0)>0)
check('UI',not u['failures'] and u['counts']['menus']>=294)
for k,v in read('assets').items():check(k,hashlib.sha256(Path(k).read_bytes()).hexdigest()==v)
out={'checks':len(result),'failed':[k for k,v in result.items() if not v],'material_events':hits,'results':result}
print(out['checks'],out['failed'],hits)
(P/'audit.json').write_text(json.dumps(out,indent=2),encoding='utf8')
assert not out['failed']
