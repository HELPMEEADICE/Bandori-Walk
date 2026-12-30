extends SceneTree
## Offline mesh construction in the installed Godot binary. Reopen each saved bank.
const Bank := preload("res://scripts/world/mesh_bank.gd")
const REV := "meshbank-3"
var want_lod := true
var count_lods := 0
var total_faces := 0
var running := false
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func abort(reason: String) -> void:
	push_error(reason)
	failures += 1

func build_mesh(f: FileAccess) -> ArrayMesh:
	var n := f.get_32()
	var im := ImporterMesh.new()
	var faces := 0
	var lod_ok := true
	var shapes: Array[Array] = []
	for s in n:
		var v := f.get_32()
		var i := f.get_32()
		var flags := f.get_32()
		if v < 3 or i < 3 or i % 3 or v>10000000:
			abort("invalid data %s %s (%s)" % [v,i,f.get_position()])
			return null
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = f.get_buffer(v*12).to_vector3_array()
		a[Mesh.ARRAY_NORMAL] = f.get_buffer(v*12).to_vector3_array()
		a[Mesh.ARRAY_TANGENT] = f.get_buffer(v*16).to_float32_array()
		a[Mesh.ARRAY_TEX_UV] = f.get_buffer(v*8).to_vector2_array()
		if flags & 1:
			a[Mesh.ARRAY_TEX_UV2] = f.get_buffer(v*8).to_vector2_array()
		a[Mesh.ARRAY_INDEX] = f.get_buffer(i*4).to_int32_array()
		faces += int(i/3.0)
		if flags & 2: lod_ok=false
		shapes.append(a)
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES,a)
	total_faces += faces
	# Keep original corner data for LOD0. Only take index buffers, never rebuild the source normals.
	var has_lods := want_lod and lod_ok and faces > 240
	if has_lods: im.generate_lods(60.0,25.0,[])
	var result := ArrayMesh.new()
	for s in n:
		var lods := {}
		if has_lods and im.get_surface_arrays(s)[Mesh.ARRAY_VERTEX].size()==shapes[s][Mesh.ARRAY_VERTEX].size():
			for j in im.get_surface_lod_count(s):
				var dist := im.get_surface_lod_size(s,j)
				var indices := im.get_surface_lod_indices(s,j)
				if is_finite(dist) and dist>0.0 and indices.size()>=3:
					lods[dist]=indices
					count_lods+=1
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,shapes[s],[],lods)
	if result.get_surface_count()!=n:
		abort("surface count changed on conversion")
	return result

func run() -> void:
	var args := OS.get_cmdline_user_args()
	want_lod=not args.has("--no-lod")
	var start := Time.get_ticks_msec()
	var school := args[0]
	var folder := "res://.work/"+school+"/banks/"
	var target := "res://assets/schools/"+school+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target))
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder+"index.json"))
	var output := []
	var report := []
	for b in meta.chunks:
		if failures>0:break
		var fp: String=folder+b.file
		var file: String=target+"bank_"+b.file.get_basename()+".res"
		var signature: String=b.hash+REV+str(want_lod)
		var skip := false
		if FileAccess.file_exists(file) and not args.has("--force"):
			var previous: Resource=ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE)
			skip=previous!=null and previous.signature==signature and previous.meshes.size()==int(b.count) and previous.base_index==int(b.first)
		output.append(file)
		if skip:
			print("REUSE ",file)
			continue
		var f := FileAccess.open(fp,FileAccess.READ)
		if f==null or f.get_length()!=int(b.size):
			abort("exchange unreadable "+fp)
			break
		var m := Bank.new()
		m.base_index=int(b.first)
		m.signature=signature
		var before := count_lods
		var base := total_faces
		for j in int(b.count):
			var mesh := build_mesh(f)
			if mesh==null or failures>0:break
			m.meshes.append(mesh)
		if f.get_position()!=f.get_length() or failures>0:
			abort("misaligned mesh file "+fp)
			break
		f.close()
		var err:=ResourceSaver.save(m,file,ResourceSaver.FLAG_COMPRESS)
		if err!=OK:
			abort("save %s failed %s"%[file,err])
			break
		var reload: Resource=ResourceLoader.load(file,"",ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if reload==null or reload.meshes.size()!=m.meshes.size() or reload.signature!=signature:
			abort("cannot reopen "+file)
			break
		var check_count:=0
		for i in reload.meshes.size():
			var original:ArrayMesh=m.meshes[i]
			var a:ArrayMesh=reload.meshes[i]
			if not a.get_aabb().is_equal_approx(original.get_aabb()) or a.get_surface_count()!=original.get_surface_count():
				abort("bounds or surfaces changed "+file)
				break
			for s in a.get_surface_count():
				if a.surface_get_array_index_len(s)!=original.surface_get_array_index_len(s) or a.surface_get_array_len(s)!=original.surface_get_array_len(s):
					abort("vertex or index count changed "+file)
				check_count+=a.surface_get_array_index_len(s)
		if check_count!=(total_faces-base)*3:
			abort("triangles changed in "+file)
		var size := FileAccess.get_size(file)
		var row := {"bank":file,"signature":signature,"bytes":size,"meshes":m.meshes.size(),"triangles":total_faces-base,"lods":count_lods-before,"verify":failures==0}
		report.append(row)
		print("BANK ",file," ",m.meshes.size()," ",total_faces-base," faces, ",count_lods-before," LODs ",size," bytes at ",Time.get_ticks_msec()-start," ms")
		if args.has("--one"):break
		await process_frame
	if failures==0 and not args.has("--one"):
		var jfile:=FileAccess.open("res://.work/"+school+"/resources.json",FileAccess.WRITE)
		jfile.store_string(JSON.stringify(output));jfile.close()
		var audit_path := "res://reports/upstream/"+school+"_reimport.json"
		var final_rows := {}
		if FileAccess.file_exists(audit_path):
			for row in JSON.parse_string(FileAccess.get_file_as_string(audit_path)):
				if output.has(row.bank):final_rows[row.bank]=row
		for row in report:final_rows[row.bank]=row
		jfile=FileAccess.open(audit_path,FileAccess.WRITE)
		jfile.store_string(JSON.stringify(final_rows.values(),"  "));jfile.close()
	print("END ",school," errors=",failures," triangles=",total_faces," lods=",count_lods," ms=",Time.get_ticks_msec()-start)
	quit(0 if failures==0 else 2)

