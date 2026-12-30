"""Export the full candidate set as memory-mapped rows with a lookup table; query by batch or point."""
import argparse,hashlib
import stats,index
from stats import *
parser=argparse.ArgumentParser()
parser.add_argument('--tag',default='rescan')
parser.add_argument('--school',choices=['hanasakigawa','haneoka','tsukinomori'])
parser.add_argument('--batch')
parser.add_argument('--distance',type=float,default=120.)
parser.add_argument('--limit',type=int,default=20)
parser.add_argument('--publish',action='store_true')
args=parser.parse_args()
assert args.tag.isidentifier() and 0<args.distance<=620
schools=[args.school] if args.school else ['hanasakigawa','haneoka','tsukinomori']
def summary(x):
 near=(x['gap']<=.00002)&(x['cos']>0)&(x['area']>.0001)
 return dict(pairs=len(x),opposite=int((x['cos']<0).sum()),identical=int(x['exact'].sum()),priority=int(near.sum()),area=float(x['area'][near].sum(dtype=float)))
def inspect(s):
 _,_,old=load(s)
 stats.root=index.root=root/args.tag
 index.parse(s)
 a,m,x=load(s)
 mesh,objs,dups=json.loads((stats.root/(s+'.idx')).read_bytes())
 report=dict(before=summary(old),after=summary(x),objects=len(a),reused=len(mesh)-len(set(z[1] for z in mesh)),duplicates=len(dups))
 folder=Path('assets/schools')/s
 review=dict(hash=hashlib.sha256((folder/'depth.bw').read_bytes()).hexdigest(),spots=[],duplicates=[])
 def info(i,slot):
  path,j,mid,mat,multi,visible=a[i]
  return [path,j,mid,m[mat[slot]][0],multi,visible]
 for i,j in dups:
  mid,t=objs[i]
  review['duplicates'].append([info(i,0),info(j,0),t[-3:],[0,1,0],1.,0.])
 mask=(x['cos']>0)&(x['gap']<=.00002)&(x['area']>.0001)
 if args.batch:
  ids=[i for i,r in enumerate(a) if r[0].endswith('/'+args.batch)]
  mask=np.isin(x['a'],ids)|np.isin(x['b'],ids)
 cells=set()
 y=x[mask]
 for i,r in enumerate(y[np.argsort(-y['area'])]):
  p=r['p'].tolist();cell=tuple(np.floor(r['p']/2))
  row=[info(r['a'],r['s']),info(r['b'],r['t']),p,r['n'].tolist(),float(r['area']),float(r['gap'])]
  if i<args.limit:
   margin=4*max(np.spacing(np.float32(args.distance)),np.spacing(np.float32(max(map(abs,p)))))
   severity='contact' if r['cos']<0 else 'high' if r['gap']<=margin and r['area']>.0001 else 'review'
   print(json.dumps(dict(pair=row,faces=[int(r['i']),int(r['j'])],slots=[int(r['s']),int(r['t'])],severity=severity,exact=bool(r['exact']),cos=float(r['cos']))))
  if cell in cells or abs(p[0])>130 or not -200<p[2]<25:continue
  cells.add(cell)
  for item in row[:2]:item[0]=item[0].split('/')[-1]
  review['spots'].append(row)
  if len(cells)>=180 and i>=args.limit:break
 if args.publish:
  assert not args.batch
  (folder/'review.bw').write_text(json.dumps(review),encoding='utf8')
 stats.root=index.root=root
 return report
reports={s:inspect(s) for s in schools}
print(json.dumps(reports,indent=2))
if args.publish:Path('reports/z17/summary.json').write_text(json.dumps(reports,indent=2))
