"""Small exact fixtures, in metres, using the same binary ABI as the runtime capture."""
from stats import *
import struct,subprocess
exe=root/'scan.exe'
fixture=root/'fixtures.bin'
def test(t,expected,area=None,sign=None):
 with fixture.open('wb') as f:
  f.write(struct.pack('<3I9fI',1,1,3,0,0,0,1,0,0,0,1,0,0))
  for xf in [np.eye(4),t]:
   f.write(struct.pack('<I I 12f',2,0,*xf[:3,:].T.flatten()))
  f.write(struct.pack('<I',0))
 subprocess.run([str(exe),str(fixture)],check=True,stdout=subprocess.DEVNULL)
 r=np.fromfile(str(fixture)+'.hits',dtype=dtype)
 assert len(r)==expected
 if area is not None:assert abs(float(r[0]['area'])-area)<1e-6
 if sign is not None:assert np.sign(r[0]['cos'])==sign
t=np.eye(4);test(t,1,.5,1)
t[0,3]=1;test(t,0)
t[0,3]=.5;test(t,1,.125)
t[2,3]=.0007;test(t,1,.125)
t[2,3]=.002;test(t,0)
t=np.eye(4);t[0,0]=-1;t[0,3]=1;test(t,1,.25,-1)
t=np.diag([.5,.5,1.,1.]);test(t,1,.125)
t=np.eye(4);t[0,3]=1;t[1,3]=1;t[0,0]=-1;t[1,1]=-1;test(t,0)
print('8 geometry fixtures passed')
