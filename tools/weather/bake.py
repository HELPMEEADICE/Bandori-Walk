"""Offline weather data derived only from the current school's rain grid and source census."""
from pathlib import Path
import json, re, wave
import numpy as np
from scipy import ndimage as nd, signal

ROOT=Path(__file__).resolve().parents[2]
rng=np.random.default_rng(1307)
# Periodic detail volume. The macro weather field is evaluated analytically.
volume=np.zeros((96,)*3)
for freq,weight in [(4,1),(8,.56),(16,.31),(32,.17),(48,.09)]:
    volume+=weight*nd.zoom(rng.normal(size=(freq,)*3),96/freq,order=3,mode='grid-wrap',grid_mode=True)
np.clip(128+volume*48,0,255).astype('u1').tofile(ROOT/'assets/cloud.bw')
# Procedural non-musical noise with staggered arrivals, no recorded material.
t=np.arange(48000*5)/48000
sound=np.zeros_like(t)
for start,cut,decay,level in [(0,1400,7,.48),(.08,225,1.6,1),(.26,140,1.4,.77),(.64,90,.91,.82),(1.13,119,1.25,.55)]:
    rumble=signal.sosfilt(signal.butter(3,[34,cut],fs=48000,btype='bandpass',output='sos'),rng.normal(size=len(t)))
    x=np.maximum(t-start,0)
    sound+=level*rumble/rumble.std()*np.exp(-x*decay)*(1-np.exp(-180*x))
sound*=np.minimum(1,(5-t)*3)
with wave.open(str(ROOT/'assets/audio/field/thunder.bw'),'wb') as stream:
    stream.setparams((1,2,48000,0,'NONE','NONE'))
    stream.writeframes((np.tanh(.39*sound)*27000).astype('<i2').tobytes())

for file in sorted((ROOT/'assets/schools').glob('*/rain.bw')):
    slug=file.parent.name
    rows=json.loads((ROOT/'reports/raw'/slug/'members.json').read_text(encoding='utf8'))
    roof=np.fromfile(file,'<f2').reshape(4096,4096).astype('f4')
    # Local relative heights from four directions. Ignore vertical changes at facades.
    h=roof[2::4,2::4]
    basin=np.zeros_like(h)
    for axis in (0,1):
        for step in (3,-3,7,-7):
            dh=np.roll(h,step,axis)-h
            basin+=np.where(abs(dh)<.24,np.clip(dh*7,-1,1),0)/8
    runoff=np.zeros_like(h)
    pipes=[]
    flags=[]
    for r in rows:
        if 'bounds' not in r:continue
        low,high=np.array(r['bounds'])
        x,y,z=(low+high)/2
        if re.search('Backstroke_?Flags',r['id'],re.I):
            flags.append([x,-high[1],-low[1],high[2]])
        if not re.search('Drainpipe|Downspout|Downpipe|Gutters$',r['id'],re.I) or low[2]>.9:continue
        if high[0]-low[0]>2:continue
        pipes.append([x,-y,low[2]])
        runoff[int((235-y)*1024/272),int((136+x)*1024/272)]=1
    runoff=np.minimum(1,nd.gaussian_filter(runoff,2.7)*52)
    # Sparse roof silhouettes in world coordinates, biased outward so drips never spawn inside.
    edges=[]
    for axis in (0,1):
        for sign in (1,-1):
            above=np.roll(h,sign,axis)
            sel=(above-h>2.15)&(above>2)&(h>-20)&(h<3)
            for v,u in np.argwhere(sel)[::3]:
                edges.append([round((u+.5)*272/1024-136,3),round(float(above[v,u]),3),round((v+.5)*272/1024-235,3),round(float(h[v,u]),3)])
    np.clip(128+basin*105+runoff*97,0,255).astype('u1').tofile(file.with_name('basins.bw'))
    file.with_name('edges.bw').write_text(json.dumps(dict(edges=edges,pipes=pipes,flags=flags),separators=(',',':')))
    print(slug,len(edges),len(pipes),flags)
