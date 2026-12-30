"""Second pass on original triangles. Test the declared contact patch in world metres."""
import collections,json,sys
from pathlib import Path
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'importer'))
from resources import Library,SCHOOLS,tx
out={}
for k in SCHOOLS:
    lib=Library(k)
    rows=json.loads((lib.dest/'seats.bw').read_bytes())
    flags=[]
    checks={}
    for s in rows:
        r=lib.by_id[s['id'].rsplit('@',1)[0]]
        p,t=lib.arrays(r['gid'])
        mat=tx(r['matrix'])
        if s['pan']=='up':
            a=np.deg2rad(-68)
            mat[:3,1:3]=mat[:3,1:3]@np.array([[np.cos(a),-np.sin(a)],[np.sin(a),np.cos(a)]])
        v=p[:,:3]@mat[:3,:3].T+mat[:3,3]-np.array(s['p'])
        if 'panel' in s:
            local=p[:,:3].copy()
            ax=np.array([0,.376,.047])
            angle=np.radians(69.)
            rot=np.array([[1,0,0],[0,np.cos(angle),-np.sin(angle)],[0,np.sin(angle),np.cos(angle)]])
            part=(local[:,1]>.33)&(local[:,1]<.75)&(local[:,2]>-.057)&(abs(local[:,0]-s['panel'])<.235)
            local[part]=(local[part]-ax)@rot.T+ax
            v=local@mat[:3,:3].T+mat[:3,3]-np.array(s['p'])
        a,b,c=v[t[:,:3]].transpose(1,0,2)
        u=b-a;w=c-a
        normal=np.cross(u,w)
        mask=(abs(normal[:,1])>.72*np.linalg.norm(normal,axis=1))&(a[:,1]<.105)&(a[:,1]>-.105)
        a,u,w,n=a[mask],u[mask],w[mask],normal[mask,1]
        f=np.array(s['f']);side=np.cross(f,[0,1,0])
        hits=[]
        for dx,dz in [(x,z) for x in (-.09,-.045,0,.045,.09) for z in (-.085,-.045,0,.045,.085)]:
            d=side*dx+f*dz-a
            l=(d[:,2]*w[:,0]-d[:,0]*w[:,2])/n
            h=(d[:,0]*u[:,2]-d[:,2]*u[:,0])/n
            y=(a[:,1]+l*u[:,1]+h*w[:,1])[(l>=-1e-5)&(h>=-1e-5)&(l+h<=1.00001)]
            if len(y):hits.append(float(y.max()))
        if len(hits)<8 or abs(np.median(hits))>.035:
            flags.append([s['id'],r['data'],len(hits),round(float(np.median(hits)),4) if hits else None])
    out[k]=flags
    print(k,len(flags),collections.Counter(i[1] for i in flags).most_common(12),flags[:3])
Path('reports/seats/support.json').write_text(json.dumps(out,indent=1,ensure_ascii=False),encoding='utf8')
