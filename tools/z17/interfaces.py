"""Haneoka resident joints, in Godot metres. Keep a single owner of the shared plane."""
from repair import *
s='haneoka'
from joints import Joints
scene=Joints(s)
joint,get,log=scene.joint,scene.get,scene.log
joint((318,1,'Concrete'),(0,0,'Wall'),2,-34.5)
joint((6916,0,'Wall'),(0,0,'Wall'),2,-34.5)
joint((6916,0,'Wall'),(6918,0,'Genkan'),1,.333)
joint((2657,1,'Concrete'),(2385,0,'Wall'),2,-103.16)
joint((8117,0,'Concrete'),(2385,0,'Wall'),2,-103.16)
joint((8117,0,'Concrete'),(8117,1,'Tile'),1,.33)
# The two pond boxes sit inside an opaque tiled basin. Render only their free surfaces.
water,_=get(8731,4,'Pond')
ix=water[2][0][1];v=water[1][0]
assert len(ix)==24 and abs(v[:,1].max()-.229)<1e-6
top=ix[(v[ix,1]==v[:,1].max()).all(axis=1)]
assert len(top)==4
water[2][0]=(0,top)
log.append([8731,4,[[0,20,0,0]]])
scene.save()
Path('reports/z17/interfaces.json').write_text(json.dumps(log))
