extends SceneTree
## Offline conversion only. The native banks and original drawings stay untouched.
const Manager=preload("res://scripts/world/school_manager.gd")
const Bank=preload("res://scripts/world/mesh_bank.gd")
const Geo=preload("res://scripts/world/geometry.gd")
const Reduce=preload("reduce.gd")
const OUT="res://.work/web012/zones/"
var data:Dictionary
var directory:String
var folder:String
var rooms:Dictionary
var devices:Dictionary
var owners:Dictionary
var slabs:Array
var core:Dictionary
var spawn:Vector3
var members_in:int
var members_out:int
var lod_cache:Dictionary

func sector(r:int,v:Vector3,kind:String)->Dictionary:
	var step:=Vector3(12,4,12)
	if kind=="shell":step=Vector3(32,12,32)
	if kind=="canopy":step=Vector3(6,6,6)
	var cell:=Vector3i((v/step).floor())
	var key:=[kind,r,cell]
	if not rooms.has(key):
		rooms[key]={"room":r,"kind":kind,"items":{},"boxes":[],"moving":{}}
	return rooms[key]

func extend(zone:Dictionary,box:AABB)->void:
	zone.bounds=zone.bounds.merge(box) if zone.has("bounds") else box

func owner(pt:Vector3)->int:
	var found:=-1
	var best:=INF
	for e in slabs:
		var b:AABB=e[0]
		if pt.x<b.position.x-.2 or pt.x>b.end.x+.2 or pt.z<b.position.z-.2 or pt.z>b.end.z+.2:continue
		var h:=pt.y-b.end.y
		if h<-.10 or h>4.5:continue
		var score:=absf(h)+minf(5.,b.size.x*b.size.z*.0005)
		if b.size.x*b.size.z>1200.:score+=3.
		if score<best:
			found=e[1]
			best=score
	return found

func zones()->void:
	var support:=[]
	for b in data.static:
		var box:=Geo.room_area(Geo.xf(b[0]),Geo.v(b[1]))
		var r:=int(b[3])
		if b[2] in ["floor","landing","platform","roof","terrain","street"]:
			slabs.append([box,r])
		# Large solids are structural, even where the source calls them furniture.
		if b[2] in ["desk","seat","fixture","bag","animal","feed","solid"] and box.size.length()<3.6 and box.size.y<2.45:
			var page:=sector(r,box.get_center(),"physics")
			page.boxes.append(b)
			extend(page,box)
		else:support.append(b)
	data.static=support
	for key in data.moving.keys():
		var g:Dictionary=data.moving[key]
		var r:=int(g.room)
		for part in g.parts:
			owners[part.name]=r
			for child in part.get("children",[]):owners[child[0]]=r
		if g.kind not in ["drawer","cabinet","cubicle","other"]:continue
		if g.parts.is_empty() or g.has("mounts"):continue
		var pt:=Geo.xf(g.parts[0].base).origin
		var page:=sector(r,pt,"fixture")
		page.moving[key]=g
		extend(page,AABB(pt,Vector3.ZERO))
		for part in g.parts:
			devices[part.name]=page
			for child in part.get("children",[]):devices[child[0]]=page
			for box in part.boxes:extend(page,Geo.room_area(Geo.xf(part.base)*Geo.xf(box[0]),Geo.v(box[1])))
		data.moving.erase(key)

func collect(row:Array,mesh:ArrayMesh)->void:
	var g:Array=row[1]
	var slot:=int(row[0])
	var local:=mesh.get_aabb()
	var cat:=int(g[2])
	if slot<0:
		members_in+=1
		var zone:=sector(owner(local.get_center()),local.get_center(),"shadow")
		extend(zone,local)
		zone.items[[slot,mesh.get_instance_id()]]=[slot,g,mesh]
		return
	var original:Array=g[4]
	members_in+=original.size()
	for m in original:
		var label:String=m[0]
		var box:=Geo.xf(m[1])*local
		var pt:=box.get_center()
		var r:int=owners.get(label,-1)
		var page:Dictionary
		var batch:Variant=slot
		if devices.has(label):
			page=devices[label]
		elif not label.is_empty():
			page=core
			# Preserve individual IDs and the transforms of operable leaves.
			# Lift cabins, curtains and clocks must remain ordinary instances.
			if r>=0 and cat in [0,3] and not label.contains("Drape") and not label.contains("Curtain") and not label.contains("Blind") and not label.contains("Shade") and not data.lifts.get("visuals",{}).has(label) and not data.lifts.get("followers",{}).has(label):
				batch=[int(pt.x/24),int(pt.y/8),int(pt.z/24)]
		else:
			r=owner(pt)
			var span:=box.size.length()
			var kind:="canopy" if cat==2 else ("shell" if span>12. or box.size.y>5. else "finish" if cat==1 or span<2.4 else "room")
			# Planar exterior lettering and banners must not lose individual strokes.
			if cat==1 and box.size[box.size.min_axis_index()]<.15 and span>1.2:kind="sign"
			if kind=="room" and box.size.y>1.5 and box.position.y<2. and g[1].any(func(i):return "Glass" in str(data.materials[int(i)][0])):kind="sign"
			if kind=="shell" and span>32.:r=-1
			page=sector(r,pt,kind)
		var key:=[mesh.get_instance_id(),g[1],cat,g[3],g.slice(5),batch]
		if not page.items.has(key):
			var group:=g.duplicate()
			group[4]=[]
			page.items[key]=[slot,group,mesh]
		page.items[key][1][4].append(m)
		extend(page,box)

func write_bank(path:String,bank:Bank)->bool:
	# Deterministic local subresource IDs let identical mesh banks share blocks.
	var assigned:={}
	for j in bank.meshes.size():
		var mesh:ArrayMesh=bank.meshes[j]
		if not assigned.has(mesh):
			mesh.resource_scene_unique_id="Geo%04d"%j
			assigned[mesh]=true
	return ResourceSaver.save(bank,directory+path)==OK

func emit(page:Dictionary,n:int)->bool:
	var bank:=Bank.new()
	var low:=Bank.new()
	var indices:={}
	var rows:=[]
	var two:=false
	var size:=0
	for item in page.items.values():
		var mesh:ArrayMesh=item[2]
		var g:Array=item[1]
		var id:=[mesh.get_instance_id(),g[1]]
		if not indices.has(id):
			indices[id]=bank.meshes.size()
			bank.meshes.append(mesh)
			var coarse:=mesh
			var cost:=0
			for i in mesh.get_surface_count():cost+=mesh.surface_get_array_len(i)
			if cost>1500 and page.kind in ["canopy","shell","room","finish","shadow"]:
				if not lod_cache.has(mesh):
					lod_cache[mesh]=Reduce.preview(mesh,.34 if page.kind=="canopy" else .18)
				coarse=lod_cache[mesh]
			low.meshes.append(coarse)
			two=two or coarse!=mesh
			size+=cost
		g[0]=indices[id]
		members_out+=maxi(1,g[4].size())
		rows.append([item[0],g])
	var box:AABB=page.bounds
	var c:=box.get_center()
	var d:=box.size*.5
	var path:="zone%04d.res"%n
	if not write_bank(path,bank):return false
	var meta:={"path":folder+path,"rows":rows,"bytes":FileAccess.get_size(directory+path),"room":page.room,
		"kind":page.kind,"center":[c.x,c.y,c.z],"half":[d.x,d.y,d.z],"radius":d.length(),"limit":32.,
		"boxes":page.boxes,"moving":page.moving,"vertices":size}
	if two and page.kind!="shadow":
		var preview:="lod%04d.res"%n
		if not write_bank(preview,low):return false
		meta.preview=folder+preview
		meta.coarse_bytes=FileAccess.get_size(directory+preview)
	elif two:
		if not write_bank(path,low):return false
		meta.bytes=FileAccess.get_size(directory+path)
	data.pages.append(meta)
	return true

func bake(id:String)->bool:
	folder="res://assets/schools/"+id+"/"
	directory=OUT+id+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var manager:=Manager.new()
	data=manager._decode(id,false).source
	manager.free()
	if not data.has("pages"):return false
	core={"items":{}}
	rooms={};devices={};owners={};slabs=[];members_in=0;members_out=0;lod_cache={}
	spawn=Geo.v(data.spawn)
	zones()
	var sources:Array=[]
	for path in data.banks:
		var b=load(path)
		if b.base_index!=sources.size():return false
		sources.append_array(b.meshes)
	for row in data.draws:collect(row,sources[int(row[1][0])])
	for pair in data.get("pinned",[]):collect(pair[1],load(pair[0]).meshes[int(pair[1][1][0])])
	for p in data.pages:
		var b=load(p.path)
		for row in p.rows:collect(row,b.meshes[int(row[1][0])])
	data.erase("pinned")
	data.erase("wall_vertices")
	data.erase("wall_indices")
	data.erase("occluders")
	data.pages=[]
	data.banks=[]
	data.draws=[]
	var bank:=Bank.new()
	var index:={}
	for item in core.items.values():
		var mesh:ArrayMesh=item[2]
		var g:Array=item[1]
		var key:=[mesh.get_instance_id(),g[1]]
		if not index.has(key):
			index[key]=bank.meshes.size()
			bank.meshes.append(mesh)
		g[0]=index[key]
		data.draws.append([item[0],g])
		members_out+=g[4].size()
	var start:=0
	while start<bank.meshes.size():
		var chunk:=Bank.new()
		chunk.base_index=start
		var cost:=0
		while start<bank.meshes.size() and cost<46000:
			var mesh:=bank.meshes[start]
			chunk.meshes.append(mesh)
			for s in mesh.get_surface_count():cost+=mesh.surface_get_array_len(s)
			start+=1
		var file:="core%03d.res"%data.banks.size()
		if not write_bank(file,chunk):return false
		data.banks.append(folder+file)
	print("WEB_CORE ",id," ",bank.meshes.size()," meshes ",data.draws.size()," draws, sectors ",rooms.size())
	for page in rooms.values():
		if not emit(page,data.pages.size()):return false
	if members_out!=members_in:return false
	var f:=FileAccess.open(directory+"world.bw",FileAccess.WRITE)
	f.store_buffer(JSON.stringify(data,"",false,true).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	f.close()
	print("WEB_ZONES ",id," members ",members_out," pages ",data.pages.size()," previews ",data.pages.filter(func(p):return p.has("preview")).size())
	return true

func _initialize():
	for id in ["hanasakigawa","haneoka","tsukinomori"]:
		if not bake(id):
			quit(1)
			return
	quit()
