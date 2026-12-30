import bpy,json,sys,pathlib
school=sys.argv[-1]
rows=json.loads(pathlib.Path('reports/raw',school,'members.json').read_bytes())
out={}
for r in rows:
 if not r.get('gid'):continue
 o=bpy.data.objects.get(r['name'])
 if not o or o.type!='MESH':continue
 err=max(abs(a-b) for row,src in zip(o.matrix_world,r['matrix']) for a,b in zip(row,src))
 out[r['id']]=round(err,6)
pathlib.Path('.work',school,'seat_check.json').write_text(json.dumps(out))
print(bpy.app.version,len(out),max(out.values()))
