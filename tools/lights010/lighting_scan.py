import bpy,json,re,sys
out={}
for o in bpy.context.scene.objects:
 if o.type not in ('MESH','LIGHT'):continue
 m=[a.name for a in o.data.materials if a] if o.type=='MESH' else []
 if o.type=='LIGHT' or re.search('panelglass|panelcool|panelwarm|globe|lamp|light|switch|lumin|emit|emiss|exit|sconce|fluor|chandelier|灯|照明|開關|开关',o.name+' '+o.data.name+' '+' '.join(m),re.I):
  out[o.name]=[o.type,o.data.name,m,list(o.dimensions),list(o.matrix_world.translation),str(o.get('room_id',''))]
json.dump(out,open('reports/lights010/'+sys.argv[-1]+'.json','w'))
print(len(out))
