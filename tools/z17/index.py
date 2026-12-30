from stats import *
import hashlib,struct,collections
def parse(s):
 a,m=json.loads((root/(s+'.json')).read_bytes())
 f=(root/(s+'.bin')).open('rb')
 u=lambda:struct.unpack('<I',f.read(4))[0]
 meshes=[];seen={};dup=[];objs=[]; hashes={}
 while (op:=u()):
  if op==1:
   start=f.tell();surfs=[]
   for _ in range(u()):
    n=u();p=f.tell();f.seek(n*12,1);k=u();f.seek(k*4,1)
    surfs.append([p,n,k])
   end=f.tell();f.seek(start);h=hashlib.sha256(f.read(end-start)).hexdigest()
   meshes.append([surfs,hashes.setdefault(h,len(meshes))])
  else:
   assert op==2
   mid=u();t=f.read(48);i=len(objs)
   key=meshes[mid][1],t,tuple(a[i][3])
   if key in seen:dup.append([i,seen[key]])
   seen[key]=i
   objs.append([mid,struct.unpack('<12f',t)])
 assert len(objs)==len(a)
 print(s,'repeat mesh buffers',len(meshes)-len(hashes),'repeat objects',len(dup),[(a[i][:2],a[j][:2]) for i,j in dup[:2]])
 (root/(s+'.idx')).write_text(json.dumps([meshes,objs,dup]))
def rank(s):
 a,m,x=load(s)
 sel=(x['cos']>0)&(x['gap']<.00002)&(x['area']>.0001)
 y=x[sel];cells=set();spots=[]
 for r in y[np.argsort(-y['area'])]:
  key=tuple(np.floor(r['p']/3))
  if key in cells:continue
  if s=='hanasakigawa' and len(spots)>=10 and (abs(r['p'][0])>80 or not -150<r['p'][2]<10):continue
  cells.add(key)
  inf=[]
  for k,j in [('a','s'),('b','t')]:
   path,inst,mid,mat,*_=a[r[k]]
   inf.append([path.split('/')[-1],inst,mid,m[mat[r[j]]][0]])
  spots.append([*inf,r['p'].tolist(),r['n'].tolist(),float(r['area']),float(r['gap'])])
  if len(spots)>=120:break
 print(s,len(x),int(x['exact'].sum()),int((x['cos']<0).sum()),len(y))
 for z in spots[:10]:print(z[0][0::3],z[1][0::3],np.round(z[2],2),round(z[4],4))
 Path('reports/z17',s+'.json').write_text(json.dumps(spots,ensure_ascii=False),encoding='utf8')
if __name__=='__main__':
 for s in sys.argv[1:]:
  parse(s)
  if (root/(s+'.bin.hits')).exists():rank(s)
