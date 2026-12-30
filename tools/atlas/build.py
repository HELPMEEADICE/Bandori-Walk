from pathlib import Path as P
import json,zlib,sys
from nav import bake
schools={'haneoka':([.36,3.96,7.56,11.16,14.76,18.36],[-102,-196,86,10]),'hanasakigawa':([0,3.6,7.2,10.8,14.4],[-90,-140,90,10]),'tsukinomori':([.3,4.5,8.7,12.9],[-84,-122,82,10])}
def write(p,d):
 p.write_bytes(zlib.compress(json.dumps(d,ensure_ascii=False,separators=(',',':')).encode(),9))
for k,(levels,bounds) in schools.items():
 if sys.argv[2:] and k not in sys.argv[2:]:continue
 dest=P('assets/schools',k)
 a=json.loads(zlib.decompress((dest/'campus.bw').read_bytes()))
 root=P('..',k.title())
 if k=='haneoka':root/='Project_Haneoka'
 if 'nav' in sys.argv:write(dest/'walk.bw',bake(a,levels,[-90,-194,90,10] if k=='hanasakigawa' else bounds))
 else:
  from survey import survey
  write(dest/'atlas.bw',survey(k,root,a,levels,bounds))
