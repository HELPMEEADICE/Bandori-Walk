"""Blender -b Master -P project.py -- key. Orthographic XY survey, no scene edits."""
import bpy,json,sys,re
from pathlib import Path
k=sys.argv[-1]
rows=[]
for o in bpy.context.scene.objects:
 if o.type!='MESH' or o.hide_render:continue
 n=o.name
 site=re.search('Paving|Surface|Garden|Walk|Ground|Terrain|Court|Path|Field|Road|Sport|Pave|Tennis|Pitch|Avenue|Promenade|Deck',n,re.I)
 if not site and not re.search('Slab|Floor|Roof|Raft|Foundation|Plate|Finish',n,re.I):continue
 m=o.matrix_world
 v=[m@p.co for p in o.data.vertices]
 for face in o.data.polygons:
  if face.area<.4 or (m.to_3x3()@face.normal).z<.99:continue
  a=[v[i] for i in face.vertices]
  if max(p.z for p in a)>25:continue
  rows.append([n,round(a[0].z,3),[[round(p.x,3),round(-p.y,3)] for p in a]])
Path('.work',k+'-xy.json').write_text(json.dumps(rows))
