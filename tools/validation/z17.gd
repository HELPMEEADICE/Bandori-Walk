extends "res://tools/validation/weather.gd"

func dump(c):
	var s=c.stream
	s.set_process(false)
	for p in s.pages:p.radius+=10000.
	await s.prime(Vector3.ZERO)
	for p in s.pages:p.radius-=10000.
	assert(s.active.size()==s.pages.size())
	var base="res://.work/z17/"+OS.get_environment("ZTAG")+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base))
	var f=FileAccess.open(base+slug+".bin",FileAccess.WRITE)
	var seen={}
	var table=[]
	var nodes=c.find_children("*","MeshInstance3D",true,false)+c.find_children("*","MultiMeshInstance3D",true,false)
	nodes.sort_custom(func(a,b):return a.name<b.name)
	for n in nodes:
		if n.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:continue
		var mm=n.multimesh if n is MultiMeshInstance3D else null
		var m=mm.mesh if mm else n.mesh
		if not m or not m is ArrayMesh:continue
		var id=m.get_instance_id()
		if not seen.has(id):
			seen[id]=seen.size()
			f.store_32(1)
			f.store_32(m.get_surface_count())
			for j in m.get_surface_count():
				var a=m.surface_get_arrays(j)
				var v=a[Mesh.ARRAY_VERTEX]
				var ix=a[Mesh.ARRAY_INDEX]
				f.store_32(v.size())
				f.store_buffer(v.to_byte_array())
				f.store_32(ix.size() if ix!=null else 0)
				if ix!=null:f.store_buffer(ix.to_byte_array())
		var mats=[]
		for j in m.get_surface_count():
			var mat=m.surface_get_material(j) if mm else n.get_active_material(j)
			mats.append(c.all_materials.find(mat))
		for j in (mm.instance_count if mm else 1):
			var t=n.global_transform*mm.get_instance_transform(j) if mm else n.global_transform
			f.store_32(2)
			f.store_32(seen[id])
			for k in [t.basis.x,t.basis.y,t.basis.z,t.origin]:
				f.store_buffer(PackedVector3Array([k]).to_byte_array())
			table.append([str(n.get_path()),j,seen[id],mats,mm!=null,n.visible])
	f.store_32(0)
	f.close()
	f=FileAccess.open(base+slug+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify([table,c.data.materials]))
	f.close()
	print("DUMP ",slug," ",table.size()," ",seen.size())
	s.set_process(true)

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	host.set_value("quality",2)
	await host.manager.finished
	for k in 3:
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		slug=host.manager.current.school
		await dump(host.manager.current)
	get_tree().quit()
