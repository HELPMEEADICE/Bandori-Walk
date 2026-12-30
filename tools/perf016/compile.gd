extends SceneTree
const Bank=preload("res://scripts/world/mesh_bank.gd")
var rows:=[]
var faces:=0
var layers:=0

func mesh(f:FileAccess)->ArrayMesh:
	var m:=ArrayMesh.new()
	for s in f.get_32():
		var n:=f.get_32()
		var k:=f.get_32()
		var flags:=f.get_32()
		var count:=f.get_32()
		var a:=[]
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=f.get_buffer(12*n).to_vector3_array()
		if not flags&4:
			a[Mesh.ARRAY_NORMAL]=f.get_buffer(12*n).to_vector3_array()
			a[Mesh.ARRAY_TANGENT]=f.get_buffer(16*n).to_float32_array()
			a[Mesh.ARRAY_TEX_UV]=f.get_buffer(8*n).to_vector2_array()
			if flags&1:a[Mesh.ARRAY_TEX_UV2]=f.get_buffer(8*n).to_vector2_array()
		a[Mesh.ARRAY_INDEX]=f.get_buffer(k*4).to_int32_array()
		if not flags&4:faces+=k/3
		var lods:={}
		for j in count:
			var d:=f.get_float()
			lods[d]=f.get_buffer(4*f.get_32()).to_int32_array()
		layers+=lods.size()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],lods,Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES if flags&8 else 0)
		if m.get_surface_count()!=s+1:return null
	return m

func compile_school(id:String)->bool:
	var dir:="res://.work/p16/"+id+"/"
	var banks:Array=JSON.parse_string(FileAccess.get_file_as_string(dir+"banks.json"))
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(dir+"manifest.json"))
	var root:="res://assets/schools/"+id+"/"
	var total:=0
	faces=0
	layers=0
	if FileAccess.get_sha256(root+"campus.bw")!=manifest.source:return false
	for i in banks.size():
		var b:Dictionary=banks[i]
		var path:=dir+"%04d.stream"%i
		if FileAccess.get_sha256(path)!=b.hash:return false
		var f:=FileAccess.open(path,FileAccess.READ)
		var bank:=Bank.new()
		bank.signature=b.hash
		bank.base_index=int(b.base)
		for j in int(b.count):
			var item:=mesh(f)
			if not item:return false
			bank.meshes.append(item)
		if f.get_position()!=f.get_length():return false
		f.close()
		if ResourceSaver.save(bank,b.path,ResourceSaver.FLAG_COMPRESS)!=OK:return false
		var check=ResourceLoader.load(b.path,"",ResourceLoader.CACHE_MODE_IGNORE)
		if not check or check.signature!=bank.signature or check.meshes.size()!=bank.meshes.size():return false
		for j in bank.meshes.size():
			var original:ArrayMesh=bank.meshes[j]
			var copy:ArrayMesh=check.meshes[j]
			if copy.get_surface_count()!=original.get_surface_count() or not original.get_aabb().is_equal_approx(copy.get_aabb()):return false
			for s in copy.get_surface_count():
				if original.surface_get_array_index_len(s)!=copy.surface_get_array_index_len(s):return false
		total+=FileAccess.get_size(b.path)
		if i%20==0:print(id," ",i," / ",banks.size())
	if faces!=int(manifest.stats.src_faces):return false
	manifest.stats.bytes=total
	manifest.stats.lod_buffers=layers
	rows.append([id,manifest.stats])
	var out:=FileAccess.open(root+"stream.bw",FileAccess.WRITE)
	out.store_buffer(JSON.stringify(manifest).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	out.close()
	print("BUILT ",id," ",manifest.stats)
	return true

func _initialize():
	for id in OS.get_cmdline_user_args():
		if not compile_school(id):
			push_error("Failed: "+id)
			quit(1)
			return
	var file:=FileAccess.open("res://reports/perf016/build.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(rows,"  "))
	file.close()
	quit()
