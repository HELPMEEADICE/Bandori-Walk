"""Generate support strips tangent to the measured nosings of contiguous stair flights.

The original steps still provide physical side/back surfaces. An upward-facing strip
over each straight flight keeps a round capsule from catching its leading edge.
No visible meshes are simplified or otherwise modified by this pass.
"""
import math
from collections import defaultdict
import numpy as np
from resources import flat, point

def add_flights(boxes):
    up=np.array([0.,1.,0.])
    run_candidates=defaultdict(list)
    provenance=[]
    terraces=[]
    for i,(mat,dim,kind,room,layer,obj) in enumerate(boxes):
        if kind in ('floor','landing','stair','platform','roof','pavement') and min(dim[0],dim[2])>.49:
            m=np.asarray(mat).reshape(3,4)
            if m[1,1]>.999:terraces.append((i,m,np.asarray(dim)*.5,m[1,3]+dim[1]*.5))
        if kind not in ('tread','stair','step'): continue
        xf=np.asarray(mat).reshape(3,4)
        if xf[1,1]<.999: continue
        along=0 if dim[0]<dim[2] else 2
        if not .17<=dim[along]<=.98 or dim[2-along]<.76: continue
        c=xf[:,3]+up*dim[1]*.5
        run_candidates[obj,room].append((i,c,xf[:,along],dim[along],dim[2-along]))
    for (obj,room),items in run_candidates.items():
        follow={}; after=set()
        for i,c,t,L,w in items:
            for j,q,o,r,u in items:
                h=q[1]-c[1]
                if not .065<h<.229 or abs(t@o)<.999 or abs(w-u)>.055:continue
                direct=q-c-up*h
                length=np.linalg.norm(direct)
                if abs(length-(L+r)*.5)>.028 or abs(t@direct)<length-.00015: continue
                if i in follow or j in after:continue
                follow[i]=j;after.add(j)
        byid={item[0]:item for item in items}
        for head in sorted(set(follow)-after):
            line=[head]
            while line[-1] in follow:line.append(follow[line[-1]])
            def nose(ix,d):
                n,c,t,r,w=byid[ix]
                return c-d*r*.5
            start=0
            while start<len(line)-1:
                d=byid[line[start+1]][1]-byid[line[start]][1]
                d[1]=0.;d=d/np.linalg.norm(d)
                first=nose(line[start],d)
                delta=nose(line[start+1],d)-first
                end=start+1
                while end+1<len(line) and np.linalg.norm(nose(line[end+1],d)-(first+delta*(end+1-start)))<.012:
                    end+=1
                low=first-delta if start==0 else first
                high=nose(line[end],d)
                # A landing is frequently the very last riser. Require the measured
                # top and edge to match before extending a flight onto that surface.
                landing=None
                if end==len(line)-1:
                    goal=high+delta
                    for node,mt,half,y in terraces:
                        if abs(goal[1]-y)>.021:continue
                        a=mt[:,:3].T@(goal-mt[:,3])
                        axis=mt[:,:3].T@d
                        diff=np.abs(a)-half
                        if max(diff[0],diff[2])>.045 or max(diff[0],diff[2])<-.085:continue
                        if np.any((np.abs(a+axis*.09)-half)[[0,2]]>.002):continue
                        high=goal.copy()
                        high[1]=y
                        landing=node
                        break
                run=delta@d
                length=np.linalg.norm(high-low)
                slope=(high-low)/length
                height=(high-low)[1]*run/float((high-low)@d)
                if .17<run<.60 and .10<height/run<.90:
                    normal=up-d*(height/run)
                    normal/=np.linalg.norm(normal)
                    # Follow Godot's right-handed local axes. End face is below the landing.
                    xaxis=np.cross(normal,slope)
                    thick=.048
                    p=(high+low)*.5+up*.0045-normal*thick*.5
                    width=min(byid[line[k]][4] for k in range(start,end+1))
                    mat=np.column_stack((xaxis,normal,slope,p))
                    assert abs(np.linalg.det(mat[:,:3])-1.)<1e-5
                    idx=len(boxes)
                    boxes.append([flat(mat),point((width-.013,thick,length+.009)),'ramp',room,1,obj+'::supported'])
                    provenance.append(dict(owner=obj,index=idx,treads=line[start:end+1],landing=landing,from_m=point(low),to_m=point(high),width=round(width-.013,5),slope_degrees=round(math.degrees(math.atan(height/run)),3)))
                start=end
    return provenance
