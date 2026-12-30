from pathlib import Path
import numpy as np,json,sys
root=Path('.work/z17')
dtype=np.dtype([('a','u4'),('s','u4'),('i','u4'),('b','u4'),('t','u4'),('j','u4'),('exact','u4'),('p','f4',3),('n','f4',3),('area','f4'),('gap','f4'),('cos','f4')])
def load(s):
 a,m=json.loads((root/(s+'.json')).read_bytes())
 x=np.memmap(root/(s+'.bin.hits'),dtype=dtype,mode='r')
 return a,m,x
if __name__=='__main__':
 for s in sys.argv[1:]:
  a,m,x=load(s)
  print(s,len(x),np.sum(x['exact']),np.sum(x['cos']<0),np.sum(x['gap']<=.00002))
  for r in x[np.argsort(-x['area'])[:9]]:
   def info(o,u):
    n,j,mid,mat,*_=a[r[o]]
    return n.split('/')[-1],j,mid,m[mat[r[u]]][0]
   print(info('a','s'),info('b','t'),r['p'],r['area'],r['gap'],r['cos'],r['exact'])
