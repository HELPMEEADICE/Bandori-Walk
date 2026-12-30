import re,json,math
from pathlib import Path
import numpy as np
import shapely as s
from PIL import Image,ImageDraw
from collections import defaultdict

def survey(k,root,a,levels,bounds):
 def floor(y):return min(range(len(levels)),key=lambda i:abs(levels[i]-y))+1
 def quad(m,size):
  R=np.reshape(m,(3,4))
  w,h,d=np.array(size)/2
  return np.round([((R@p)[[0,2]]) for p in ((-w,0,-d,1),(w,0,-d,1),(w,0,d,1),(-w,0,d,1))],3).flatten().tolist()
 data=[];places=[];slabs=defaultdict(list);trees=set()
 def add(f,t,xy,id=''):
  data.append([f,t,xy,id])
 def poi(id,name,kind,x,y,z,block='',refs=()):
  places.append(dict(id=id,name=name,kind=kind,p=[round(x,3),round(y,3),round(z,3)],f=floor(y),block=block,refs=refs[:3]))
 rows=json.loads((root/'research/rooms.json').read_bytes())
 if type(rows)==dict:rows=list(rows.values())
 for r in rows:
  block=r.get('building',r.get('block'))
  if 'box' in r:
   u,v,w,h=r['box'];w-=u;h-=v
   if block in ('A','W','M'):w,h=h,w
   x,y=r['center'];l,b,t,d=x-w/2,y-h/2,x+w/2,y+h/2
  else:l,b,t,d=r.get('bbox',r.get('rect'))
  name=r.get('name',r.get('label'))
  poi(r['id'],name,r['kind'],(l+t)/2,r['z'],-(b+d)/2,block,r.get('refs',[]))
  add(r['floor'],'room',np.round([l,-d,t,-d,t,-b,l,-b],3).tolist(),r['id'])
 for p in a['places']:
  if p['id'] not in {r['id'] for r in rows} and p['name']!='PLACE_LIFT':
   poi(p['id'],p['name'],p['name'][6:].lower(),*p['point'],p['code'])
 for key,c in a['lifts'].get('cars',{}).items():
  x,_,z=c['origin']
  for i,y in enumerate(c['stops']):poi('Lift'+key+str(i+1),'PLACE_LIFT','lift',x,y,z-1.1*c['sign'],c['block'])
 for m,size,t,r,layer,n in a['static']:
  x,y,z=m[3::4];w,h,d=size
  if k=='hanasakigawa' and -194<z<=bounds[1] and abs(x)<90:
   if t=='floor' and n.startswith(('City.North.Street','City.RoadDeck')):
    poly=s.Polygon(np.reshape(quad(m,size),(-1,2))).intersection(s.box(-90,-194,90,-136))
    if poly.area>0:add(0,'path',np.round(poly.exterior.coords[:-1],3).flatten().tolist())
   elif t=='solid' and h>1.5 and min(w,d)>.8:add(1,'slab',quad(m,size),'')
  if not(bounds[0]<x<bounds[2] and bounds[1]<z<bounds[3]):continue
  f=floor(y+h/2);block,fl,room=a['rooms'][r]
  if t in ('floor','roof','platform') and w*d>.6:
   if n.startswith(('City.','Perimeter.','Site.')):continue
   if n.startswith(('Field.','Tennis.','Court.')):
    add(0,'sport' if not n.startswith('Court') else 'path',quad(m,size));continue
   if y+h/2<-.5:continue
   slabs[f,block].append(s.Polygon(np.reshape(quad(m,size),(-1,2))))
  elif t=='ramp' and w*d>1 and abs(m[4])+abs(m[6])>.25:
   add(floor(y),'step',quad(m,size))
  elif re.search(r'Trees?\.|Garden.Boundary|sakura|cypress|grove',n,re.I) and h>1.4 and max(w,d)<2.5:
   trees.add((round(x,1),round(z,1)))
  elif h>1.25 and min(w,d)<.65 and max(w,d)>.3 and t not in ('desk','seat') and y-h/2<levels[-1]+1:
   for i,l in enumerate(levels):
    if y-h/2<l+1.25 and y+h/2>l+.85:
     add(i+1,'wall' if layer==1 else 'glass',quad(m,size))
  elif t=='hedge':add(0,'green',quad(m,size))
 for x,z in sorted(trees):add(0,'tree',[x,z])
 for (f,block),polys in slabs.items():
  merged=s.union_all(polys,grid_size=.02).simplify(.02)
  for g in s.get_parts(merged):
   if g.area<.7:continue
   if g.area>185 and block in ('A','B','C','W','E','M','N','S','Club','Dining','Gym','Pool','Hall') and not any(p['id']==block+'_'+str(f) for p in places):
    pt=g.representative_point()
    poi(block+'_'+str(f),'','building',pt.x,levels[f-1],pt.y,block)
   # Keep stairwells and inner courtyards open.
   for part in (s.get_parts(s.constrained_delaunay_triangles(g)) if g.interiors else [g]):
    add(f,'slab',np.round(part.exterior.coords[:-1],3).flatten().tolist(),block)
 borders={id:v for _,t,v,id in data if t=="room"}
 rooms={p['id']:p for p in places}
 for obj in a['moving'].values():
  if obj['kind'] not in ('door','gate','window'):continue
  for part in obj['parts']:
   base=np.vstack([np.reshape(part['base'],(3,4)),[0,0,0,1]])
   for loc,size,*_ in part['boxes'][:1]:
    m=(base@np.vstack([np.reshape(loc,(3,4)),[0,0,0,1]]))[:3].flatten()
    rid=a['rooms'][obj['room']][2]
    if obj['kind']=='door' and rid in borders:
     x,y,z=rooms[rid]['p']
     # Sample the corridor side of the actual leaf, including hinge offset.
     axis=0 if size[0]>size[2] else 2
     nx,nz=-m[8+axis],m[axis]
     border=borders[rid]
     nx,nz=(1,0) if min(abs(m[3]-border[i]) for i in (0,4))<min(abs(m[11]-border[i]) for i in (1,5)) else (0,1)
     sign=1 if (m[3]-x)*nx+(m[11]-z)*nz>=0 else -1
     rooms[rid].setdefault('doors',[]).append([round(m[3]+nx*sign*.8,3),y,round(m[11]+nz*sign*.8,3)])
    add(floor(m[7]-size[1]/2),'glass' if obj['kind']=='window' else 'door',quad(m,size))
 # Orthographic master survey and surface layers.
 img=Image.new('RGB',(420,420),'#f6f2e9');draw=ImageDraw.Draw(img)
 faces=json.loads(Path('.work',k+'-xy.json').read_bytes())
 for n,y,v in sorted(faces,key=lambda row:row[1]):
  if len(v)<3:continue
  scale=390/max(bounds[2]-bounds[0],bounds[3]-bounds[1])
  draw.polygon([(15+(x-bounds[0])*scale,15+(z-bounds[1])*scale) for x,z in v],fill='#aecfb6' if y<.15 else '#487594',outline='#fafafa')
  if y>.5 or y< -1.3 or n.startswith('City'):continue
  if re.search('RunningTrack|PracticeTrack|WhiteLines|RailLines|MiniPitch|PracticeLines',n):t='sportline'
  elif re.search('BlueCourt|TwoToneDeck|PitchSurface',n):t='court'
  elif re.search('Paving|Pave|Promenade|Walk|Terrace|Surface.gate',n,re.I):t='path'
  elif re.search('RunningTrack|PitchSurface|BlueCourt|Surface.field|Tennis.Sport.Tennis.Apron',n):t='sport'
  elif re.search('flowers|hedge|grass|Lawn',n,re.I):t='green'
  else:continue
  if s.Polygon(v).area>.1:add(0,t,np.ravel(v).tolist())
 img.save('reports/atlas/'+k+'-ortho.png')
 print(k,len(data),len(places),len(trees))
 lex={}
 for line in Path('tools/atlas/lexicon.txt').read_text(encoding='utf8').splitlines():
  zh,ja,ko,en=line.split(' ',3)
  lex[zh]=lex[ja]=[zh,ja,en,ko]
 lex['天文部']=lex['天文部室']
 translations=[dict(re.findall(r'msgid "(PLACE_[A-Z_]+)"\s+msgstr "([^"]+)"',Path('localization',lang+'.po').read_text(encoding='utf8'))) for lang in ('zh_CN','ja','en','ko')]
 for row in places:
  name=row['name']
  if name.startswith('PLACE_'):row['names']=[t[name] for t in translations]
  if name in lex:row['names']=lex[name]
  elif re.match('中|高',name):
   suffix=name[-3:]
   row['names']=[prefix+suffix for prefix in (['初中','中等部','Jr ','중'] if name[0]=='中' else ['高中','高等部','Sr ','고'])]
  elif name and not name.startswith('PLACE_') and '-' not in name:print('untranslated',name)
 # Choose a supported point inside the SAME footprint for non-point destinations.
 # Stair-room centres often fall in the void between flights.
 import zlib
 from scipy.sparse import coo_matrix
 from scipy.sparse.csgraph import connected_components
 walk=json.loads(zlib.decompress(Path('assets/schools',k,'walk.bw').read_bytes()))
 cells=np.array(walk['c']);edges=np.array(walk['e'])
 graph=coo_matrix((np.ones(len(edges)),edges[:,:2].astype(int).T),shape=(len(cells),)*2)
 _,group=connected_components(graph,directed=False)
 def nearest(p):
  x,y,z=p
  dx=np.clip(x,cells[:,0],cells[:,2]);dz=np.clip(z,cells[:,1],cells[:,3])
  dist=(x-dx)**2+(z-dz)**2+(y-cells[:,4])**2
  return dist,dx,dz
 gate=group[nearest(a['spawn'])[0].argmin()]
 for row in places[:]:
  if row['kind'] not in ('stair','building','pool','welcome'):continue
  if row['kind']=='building':
   block=row['block'];f=row['f']
   area=s.union_all(slabs[f,block],grid_size=.02)
  elif row['id'] in borders:area=s.Polygon(np.reshape(borders[row['id']],(-1,2)))
  else:continue
  dist,x,z=nearest(row['p'])
  candidates=np.flatnonzero((group==gate)&(dist<225)&(abs(cells[:,4]-row['p'][1])<.24))
  candidates=candidates[s.contains_xy(area,x[candidates],z[candidates])]
  if len(candidates):
   i=candidates[dist[candidates].argmin()]
   row['landing']=np.round([x[i],cells[i,4],z[i]],3).tolist()
  elif row['kind']=='building':places.remove(row)
 return dict(levels=levels,bounds=bounds,shapes=data,places=places)
