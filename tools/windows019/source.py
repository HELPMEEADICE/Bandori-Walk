import bpy,json,re,sys
out={}
for o in bpy.context.scene.objects:
 if o.type!='MESH':continue
 mats=[m.name for m in o.data.materials if m]
 if re.search('window|sash|casement|curtain|drape|blind|shade|glaz|glass|leaf[0-9]|窗|窓',o.name+' '+' '.join(mats),re.I):
  out[o.name]=[o.data.name,len(o.data.vertices),mats,list(o.dimensions),list(o.matrix_world.translation),o.parent.name if o.parent else '',list(o.keys()),[list(x) for x in o.bound_box],str(o.get("room_id","")),str(o.get("interaction",""))]
json.dump(out,open('reports/windows019/'+sys.argv[-1]+'.json','w'),ensure_ascii=True)
print(len(out))
