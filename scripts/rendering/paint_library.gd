extends RefCounted
## On-demand Blender material instances. The library owns only one campus at a time.
## No uid or import path is inferred from a human-readable display name.

const TABLE_WIDTH := 2048
var basins:ImageTexture
var school := ""
var metadata: Dictionary = {}
var recipes: Dictionary = {}
var colors: Dictionary = {}
var lamp_materials: Array[Dictionary] = []
var errors := PackedStringArray()
var _queue_name := ""
var _queued: Dictionary = {}
var _staged: Dictionary = {}
var _pending_textures: Dictionary = {}
var _queue_total := 0
var _threaded := true
var _cache: Dictionary = {}
var _textures: Dictionary = {}
var _programs: Dictionary = {}
var _table: ImageTexture
var _roof: Texture2D
var room_transfer: Texture3D
var _use_probe:=false
var _blank: Texture2D

func _read(which: String) -> Dictionary:
	var path := "res://assets/materials/%s/library.json" % which
	if not FileAccess.file_exists(path):
		_failure("No material library at " + path)
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has("materials") or str(data.get("name", "")) != which:
		_failure("Invalid material library at " + path)
		return {}
	return data

func _failure(message: String) -> void:
	if not errors.has(message):
		errors.append(message)
		push_error(message)

func _add_to_queue(path: String) -> void:
	if path.is_empty() or _queued.has(path) or _pending_textures.has(path):
		return
	if not _threaded:
		# The dummy backend can release a queued texture RID before its upload on a
		# cancelled request. Keep real decoding but synchronise construction in tests.
		var tex:=load(path) as Texture2D
		if tex:
			_pending_textures[path]=tex
		else:
			_failure("Texture load failed at "+path)
		return
	var result := ResourceLoader.load_threaded_request(path, "Texture2D", false)
	if result == OK:
		_queued[path] = true
	else:
		_failure("Cannot queue texture %s [%d]" % [path,result])

func queue_campus(which: String) -> void:
	which = which.to_lower()
	if _queue_name == which:
		return
	if not _queue_name.is_empty():
		_drain_queue(true, false)
	_queue_name = which
	_threaded=RenderingServer.get_rendering_device()!=null
	_staged = _read(which)
	for recipe in _staged.get("materials", {}).values():
		for key in ["texture", "normal", "grain_map"]:
			if recipe.has(key):
				_add_to_queue(recipe[key])
	_add_to_queue(_staged.get("colors", {}).get("cloud_map",""))
	_queue_total = _queued.size()

func _drain_queue(block: bool, keep: bool) -> void:
	for path in _queued.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if not block and status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var tex = ResourceLoader.load_threaded_get(path)
		if not tex is Texture2D:
			_failure("Texture load failed at " + str(path))
		elif keep:
			_pending_textures[path]=tex
		_queued.erase(path)
	if not keep:
		_queue_name = ""
		_staged.clear()
		_pending_textures.clear()
		_queue_total=0

func campus_progress() -> float:
	if _queue_total == 0:
		return 1.
	_drain_queue(false,true)
	return 1.0 - float(_queued.size()) / float(_queue_total)

func clear_campus() -> void:
	if not _queue_name.is_empty():
		_drain_queue(true,false)
	school = ""
	metadata = {}
	recipes = {}
	colors = {}
	_textures.clear()
	_cache.clear()
	lamp_materials.clear()
	_table = null
	_roof = null
	basins=null
	room_transfer=null
	errors.clear()

func set_campus(which: String, roof: Texture2D) -> void:
	which = which.to_lower()
	if _queue_name == which:
		_drain_queue(true,true)
		_cache.clear()
		lamp_materials.clear()
		_textures=_pending_textures
		_pending_textures={}
		metadata=_staged
		_staged={}
		_queue_name=""
		_queue_total=0
	else:
		clear_campus()
		metadata=_read(which)
	school=which
	recipes=metadata.get("materials",{})
	colors=metadata.get("colors",{})
	if _blank == null:
		var empty := Image.create(1,1,false,Image.FORMAT_RF)
		empty.fill(Color(-1000.,0.,0.,1.))
		_blank = ImageTexture.create_from_image(empty)
	_roof = roof if roof != null else _blank
	var pixels:=FileAccess.get_file_as_bytes("res://assets/schools/"+school+"/basins.bw")
	basins=ImageTexture.create_from_image(Image.create_from_data(1024,1024,false,Image.FORMAT_R8,pixels))
	_build_table()

func _build_table() -> void:
	var buf := PackedFloat32Array()
	buf.resize(TABLE_WIDTH*16)
	for recipe in recipes.values():
		if not recipe.has("slot"):
			continue
		var start := int(recipe.slot)*4
		var row := 0
		for key in ["base", "fill", "surface", "id_color"]:
			var src: Array = recipe[key]
			var address := start + row*TABLE_WIDTH*4
			buf[address]=src[0]
			buf[address+1]=src[1]
			buf[address+2]=src[2]
			buf[address+3]=src[3] if src.size()>3 else 1.
			row+=1
	_table=ImageTexture.create_from_image(Image.create_from_data(TABLE_WIDTH,4,false,Image.FORMAT_RGBAF,buf.to_byte_array()))

func shader(key: String) -> Shader:
	if not _programs.has(key):
		_programs[key]=load("res://shaders/"+key+".gdshader")
	return _programs[key]

func texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if not _textures.has(path):
		_textures[path]=load(path)
		if not _textures[path] is Texture2D:
			_failure("Missing texture: "+path)
	return _textures[path]

static func _v2(a: Array) -> Vector2:
	return Vector2(a[0],a[1])

static func _v3(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])

static func _v4(a: Array) -> Vector4:
	return Vector4(a[0],a[1],a[2],a[3])

func _pigment(mat: ShaderMaterial, r: Dictionary, attrs: Dictionary) -> void:
	var factor := 0.
	if r.has("paint_key"):
		factor = float(attrs.get(r.paint_key,0.))
	for pair in [["pigment_add","base"], ["bounce_add","fill"], ["pigment_mul","base_mul"], ["bounce_mul","fill_mul"]]:
		if not r.has(pair[1]):
			continue
		var color := _v3(r[pair[1]])
		if factor > 0.:
			color=color.lerp(_v3(r.paint[pair[1]]),factor)
		mat.set_shader_parameter(pair[0],color)
	mat.set_shader_parameter("surface_id",_v3(r.id_color))
	mat.set_shader_parameter("finish",_v4(r.surface))
	if r.has("texture"):
		var is_data: bool = r.get("texture_linear",false)
		mat.set_shader_parameter("use_bitmap",true)
		mat.set_shader_parameter("use_data",is_data)
		mat.set_shader_parameter("data_map" if is_data else "pigment_map",texture(r.texture))
	if r.has("normal"):
		mat.set_shader_parameter("relief_map",texture(r.normal))
		mat.set_shader_parameter("normal_power",r.normal_power)
	if r.get("alpha_clip",false):
		mat.set_shader_parameter("alpha_cut",true)
	if r.has("grain_map"):
		mat.set_shader_parameter("grain_map",texture(r.grain_map))
		mat.set_shader_parameter("grain_scale",_v2(r.grain_scale))
		mat.set_shader_parameter("grain",_v4(r.grain))
		if r.has("sill"):
			mat.set_shader_parameter("sill",_v2(r.sill))
		if r.has("silver"):
			mat.set_shader_parameter("silver",r.silver)
	if r.has("lift"):
		mat.set_shader_parameter("bounced_color",_v3(r.lift)*float(attrs.get(r.lift_key,0.)))
		mat.set_shader_parameter("bounced_region",int(r.western))

func _pane(mat: ShaderMaterial, r: Dictionary, attrs: Dictionary) -> void:
	mat.set_shader_parameter("opacity",r.alpha)
	mat.set_shader_parameter("glass_class",int(r.get("glass_class",0)))
	mat.set_shader_parameter("framed",float(attrs.get("framed_pane",0.)))
	mat.set_shader_parameter("facade",float(attrs.get("HNK_FacadeExposure",attrs.get("outer_pane",0.))))
	mat.set_shader_parameter("lesson",float(attrs.get("lesson",0.)))
	mat.set_shader_parameter("music",float(attrs.get("west_music",0.)))
	if attrs.has("HNK_OuterNormal"):
		var n = attrs.HNK_OuterNormal
		mat.set_shader_parameter("outside_normal",Vector3(n[0],n[2],-n[1]))
	for key in ["frost","reflection","tower","gallery","thin"]:
		if r.has(key):
			mat.set_shader_parameter(key,r[key])
	if r.has("grain_map"):
		mat.set_shader_parameter("etched",true)

func _source(mat: ShaderMaterial, r: Dictionary, attrs: Dictionary) -> void:
	var fixed_on: bool = r.get("always_lit",false)
	mat.set_shader_parameter("lamp",true)
	var native_gain := float(attrs.get("HNK_Lamp",1.))
	if r.get("off_by_default",false):
		native_gain=0.
	mat.set_shader_parameter("lamp_gain",native_gain)
	lamp_materials.append({
		"material": mat, "group": str(attrs.get("group","")), "room": str(attrs.get("room","")),
		"building": str(attrs.get("building","")), "outdoor": bool(attrs.get("outdoor",r.get("outdoor",false))),
		"native_gain":native_gain, "fixed":fixed_on
	})

func set_probe_active(enabled:bool) -> void:
	if enabled==_use_probe:return
	_use_probe=enabled
	for mat in _cache.values():
		mat.set_shader_parameter("use_probe",enabled)

func _set_shelter(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("basin_map",basins)
	mat.set_shader_parameter("use_probe",_use_probe)
	mat.set_shader_parameter("roof_map",_roof)
	if room_transfer!=null:
		mat.set_shader_parameter("room_map",room_transfer)
		mat.set_shader_parameter("has_room_map",true)

func get_material(blender_name: String, variant: Dictionary = {}) -> Material:
	var token := blender_name
	if not variant.is_empty():
		token += "|" + JSON.stringify(variant,"",true)
	if _cache.has(token):
		return _cache[token]
	var mat := ShaderMaterial.new()
	mat.resource_name=school+"/"+blender_name
	_cache[token]=mat
	if blender_name == "__palette__":
		mat.shader=shader("palette")
		_set_shelter(mat)
		mat.set_shader_parameter("pigment_table",_table)
		return mat
	if not recipes.has(blender_name):
		_failure("Unknown source material: "+school+"/"+blender_name)
		mat.shader=shader("surface")
		mat.set_shader_parameter("pigment_add",Vector3(1.,.006,.48))
		mat.set_shader_parameter("finish",Vector4(.55,.0,.2,.0))
		mat.set_shader_parameter("roof_map",_roof)
		return mat
	var r: Dictionary = recipes[blender_name]
	mat.shader=shader(r.shader)
	_set_shelter(mat)
	_pigment(mat,r,variant)
	var kind:=0
	if blender_name in ["Asphalt","StaffAsphalt","Tarmac"]:kind=1
	elif blender_name in ["Paver","BrickWalk","StoneTile","Terrace","Brick","WalkBrick","Sunbrick","Ashlar","RoseCourt","RoofBrick","Limestone","venue_LaneBrick"]:kind=2
	elif blender_name in ["Sand","Soil","Yamichi","Gravel"]:kind=3
	elif blender_name=="Lawn" or blender_name.begins_with("venue_Turf"):kind=4
	if kind!=0:mat.set_shader_parameter("soil_kind",kind)
	match r.shader:
		"glazing":
			_pane(mat,r,variant)
			if school=="haneoka" and blender_name=="AutoPane":
				mat.set_shader_parameter("smoked",true)
		"water":
			mat.set_shader_parameter("opacity",r.alpha)
			mat.render_priority=-2
		"detail":
			mat.set_shader_parameter("detail_kind",int(r.special))
		"foliage":
			mat.set_shader_parameter("leaf_kind",int(r.leaf_kind))
	if r.get("lamp",false):
		_source(mat,r,variant)
	return mat

func stats() -> Dictionary:
	return {"school":school, "recipes":recipes.size(), "textures":_textures.size(), "materials":_cache.size(), "lamp_surfaces":lamp_materials.size(), "errors":errors.size()}
