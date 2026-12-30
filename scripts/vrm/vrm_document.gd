extends RefCounted
## Validate before passing any bytes to the runtime importer. VRM is a
## self-contained GLB. Never resolve sidecars, instantiate lights or import
## third-party animation tracks. Preserve the extension data on the CPU.

const MAX_BYTES := 256 * 1024 * 1024
const MAX_PIXELS := 128 * 1024 * 1024
const REQUIRED := ["hips", "spine", "head", "leftUpperLeg", "leftLowerLeg", "leftFoot",
	"rightUpperLeg", "rightLowerLeg", "rightFoot", "leftUpperArm", "leftLowerArm",
	"leftHand", "rightUpperArm", "rightLowerArm", "rightHand"]
const PARTS := ["nodes","scenes","skins","meshes","materials","images","textures","samplers",
	"buffers","bufferViews","accessors"]

var source: Dictionary
var vrm: Dictionary
var legacy := false
var roles := {}
var state: GLTFState
var _glb: PackedByteArray
var model: Node3D

static func dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}

static func arr(v: Variant) -> Array:
	return v if v is Array else []

static func idx(v: Variant) -> int:
	return int(v) if (v is float or v is int) and is_finite(v) else -1

static func _be16(data: PackedByteArray, i: int) -> int:
	return data[i] * 256 + data[i+1]

static func _image_area(data: PackedByteArray, i: int, end: int) -> int:
	if end-i >= 24 and data.decode_u32(i) == 0x474e5089:
		if _be16(data,i+16) or _be16(data,i+20):
			return MAX_PIXELS+1
		return _be16(data,i+18) * _be16(data,i+22)
	if end-i >= 4 and _be16(data,i) == 0xffd8:
		i += 2
		while i+9 < end and data[i] == 255:
			var marker := data[i+1]
			if marker == 255:
				i += 1
				continue
			if marker in [192,193,194,195,197,198,199,201,202,203,205,206,207]:
				return _be16(data,i+5) * _be16(data,i+7)
			i += 2 + _be16(data,i+2)
	return 0

func _validate(data: PackedByteArray, start: int) -> String:
	for key in PARTS:
		if not source.get(key,[]) is Array:
			return "FORMAT"
		var items: Array = source.get(key,[])
		if items.size() > 65536:
			return "LIMIT"
		for item in items:
			if not item is Dictionary:
				return "FORMAT"
	for key in ["nodes","scenes","skins","meshes","buffers","bufferViews","accessors"]:
		if source.get(key,[]).is_empty():
			return "GEOMETRY"
	if source.buffers.size() != 1 or source.buffers[0].has("uri"):
		return "EXTERNAL"
	if source.nodes.size() > 8192 or source.get("images",[]).size() > 512:
		return "LIMIT"
	var size := idx(source.buffers[0].get("byteLength"))
	if size <= 0 or size > data.size()-start:
		return "FORMAT"
	for view in source.bufferViews:
		var offset := idx(view.get("byteOffset",0))
		var length := idx(view.get("byteLength"))
		if idx(view.get("buffer")) != 0 or offset < 0 or offset > size or length <= 0 or length > size-offset:
			return "FORMAT"
	var pixels := 0
	for image in source.get("images",[]):
		if image.has("uri"):
			return "EXTERNAL"
		var vi := idx(image.get("bufferView"))
		if vi < 0 or vi >= source.bufferViews.size():
			return "FORMAT"
		var view: Dictionary = source.bufferViews[vi]
		var offset := start+idx(view.get("byteOffset",0))
		var area := _image_area(data,offset,offset+idx(view.byteLength))
		if area <= 0:
			return "UNSUPPORTED"
		pixels += area
		if area > 67108864 or pixels > MAX_PIXELS:
			return "LIMIT"
	var samples := 0
	for accessor in source.accessors:
		var count := idx(accessor.get("count"))
		if count < 1 or count > 12000000:
			return "LIMIT"
		samples += count
		if samples > 180000000:
			return "LIMIT"
	var parent := {}
	for i in source.nodes.size():
		var children: Array = arr(source.nodes[i].get("children"))
		for child in children:
			var child_id := idx(child)
			if child_id < 0 or child_id >= source.nodes.size() or parent.has(child_id):
				return "FORMAT"
			parent[child_id] = i
	# Reject cycles / unbounded recursion before generating the scene tree.
	for i in source.nodes.size():
		var p: int = i
		for depth in 256:
			if not parent.has(p):
				break
			p = parent[p]
			if depth == 255:
				return "FORMAT"
	return _geometry()

static func _valid_id(value: Variant, size: int) -> bool:
	var i := idx(value)
	return i >= 0 and i < size and float(i) == value

static func _numbers(v: Variant, size: int) -> bool:
	if not v is Array or v.size() != size:
		return false
	for x in v:
		if typeof(x) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(x) or absf(x) > 1.e8:
			return false
	return true

func _geometry() -> String:
	# Catch missing references, oversized sparse expansions and bad ranges
	# before the engine constructs GPU resources.
	var nodes: Array = source.nodes
	var views: Array = source.bufferViews
	var access: Array = source.accessors
	var amounts := {"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT2":4,"MAT3":9,"MAT4":16}
	var sizes := {5120:1,5121:1,5122:2,5123:2,5125:4,5126:4}
	for node in nodes:
		if node.has("skin") and not _valid_id(node.skin,source.skins.size()):
			return "GEOMETRY"
		if node.has("mesh") and not _valid_id(node.mesh,source.meshes.size()):
			return "GEOMETRY"
		if node.has("children") and not node.children is Array:
			return "FORMAT"
		if node.has("matrix") and not _numbers(node.matrix,16):
			return "FORMAT"
		if node.has("translation") and not _numbers(node.translation,3):
			return "FORMAT"
		if node.has("rotation") and not _numbers(node.rotation,4):
			return "FORMAT"
		if node.has("scale") and not _numbers(node.scale,3):
			return "FORMAT"
	for scene in source.scenes:
		for index in arr(scene.get("nodes")):
			if not _valid_id(index,nodes.size()):
				return "GEOMETRY"
	for skin in source.skins:
		if arr(skin.get("joints")).is_empty():
			return "GEOMETRY"
		for index in skin.joints:
			if not _valid_id(index,nodes.size()):
				return "GEOMETRY"
		if skin.has("inverseBindMatrices"):
			if not _valid_id(skin.inverseBindMatrices,access.size()):
				return "GEOMETRY"
			var matrices: Dictionary = access[idx(skin.inverseBindMatrices)]
			if matrices.get("type") != "MAT4" or idx(matrices.get("count")) < skin.joints.size():
				return "GEOMETRY"
	var expanded := 0
	for a in access:
		var width: int = amounts.get(a.get("type"),0)*sizes.get(idx(a.get("componentType")),0)
		if not width:
			return "FORMAT"
		var count := idx(a.get("count"))
		expanded += count*width
		if expanded > 1073741824:
			return "LIMIT"
		if a.has("bufferView"):
			if not _valid_id(a.bufferView,views.size()):
				return "FORMAT"
			var view: Dictionary = views[idx(a.bufferView)]
			var stride := idx(view.get("byteStride",width))
			var offset := idx(a.get("byteOffset",0))
			if offset < 0 or offset > idx(view.byteLength) or stride < width or stride > 252:
				return "FORMAT"
			if offset+(count-1)*stride+width > idx(view.byteLength):
				return "FORMAT"
		if a.has("sparse"):
			var sparse := dict(a.sparse)
			var used := idx(sparse.get("count"))
			if used < 0 or used > count:
				return "FORMAT"
			for key in ["indices","values"]:
				var part := dict(sparse.get(key))
				if not _valid_id(part.get("bufferView"),views.size()):
					return "FORMAT"
				var view: Dictionary = views[idx(part.bufferView)]
				var bytes: int = width if key == "values" else sizes.get(idx(part.get("componentType")),0)
				var offset := idx(part.get("byteOffset",0))
				if offset < 0 or offset > idx(view.byteLength) or bytes == 0 or offset+used*bytes > idx(view.byteLength):
					return "FORMAT"
	var vertices := 0
	for mesh in source.meshes:
		var primitives := arr(mesh.get("primitives"))
		if primitives.is_empty():
			return "GEOMETRY"
		for item in primitives:
			var primitive := dict(item)
			var attrs := dict(primitive.get("attributes"))
			if not _valid_id(attrs.get("POSITION"),access.size()):
				return "GEOMETRY"
			var count := idx(access[idx(attrs.POSITION)].get("count"))
			if primitive.has("indices") and not _valid_id(primitive.indices,access.size()):
				return "GEOMETRY"
			if primitive.has("material") and not _valid_id(primitive.material,source.get("materials",[]).size()):
				return "GEOMETRY"
			var targets := arr(primitive.get("targets"))
			vertices += count*(1+targets.size())
			if vertices > 24000000:
				return "LIMIT"
			for group in [attrs]+targets:
				if not group is Dictionary:
					return "GEOMETRY"
				for key in group:
					if not _valid_id(group[key],access.size()) or idx(access[idx(group[key])].get("count")) != count:
						return "GEOMETRY"
	for ext in arr(source.get("extensionsRequired")):
		if ext not in ["VRM","VRMC_vrm","VRMC_materials_mtoon","VRMC_springBone",
			"VRMC_node_constraint","KHR_materials_emissive_strength","KHR_materials_unlit",
			"KHR_texture_transform","KHR_mesh_quantization"]:
			return "UNSUPPORTED"
	return ""

func _read_roles() -> String:
	var ext := dict(source.get("extensions"))
	legacy = not ext.has("VRMC_vrm")
	vrm = dict(ext.get("VRM" if legacy else "VRMC_vrm"))
	if vrm.is_empty():
		return "FORMAT"
	var human: Variant = dict(vrm.get("humanoid")).get("humanBones")
	if legacy:
		for item in arr(human):
			var info := dict(item)
			var key := str(info.get("bone",""))
			# 0.x uses Proximal/Intermediate to name the thumb's first two joints.
			key = key.replace("ThumbProximal","ThumbMetacarpal").replace("ThumbIntermediate","ThumbProximal")
			roles[key] = idx(info.get("node"))
	else:
		for key in dict(human):
			roles[key] = idx(dict(human[key]).get("node"))
	var used := {}
	for key in REQUIRED:
		var index: int = roles.get(key,-1)
		if index < 0 or index >= source.nodes.size() or used.has(index):
			return "HUMANOID"
		used[index] = true
	return ""

func read(path: String) -> String:
	var result:=prepare(path)
	return instantiate_model() if result.is_empty() else result

# The worker only validates and repacks data. It never creates render resources.
func prepare(path: String) -> String:
	var f := FileAccess.open(path,FileAccess.READ)
	if not f:
		return "OPEN"
	var n := f.get_length()
	if n > MAX_BYTES:
		return "LIMIT"
	if n < 32:
		return "FORMAT"
	var data := f.get_buffer(n)
	f.close()
	if data.size()!=n:return "FORMAT"
	return prepare_bytes(data)

func prepare_bytes(data:PackedByteArray)->String:
	var n:=data.size()
	if n>MAX_BYTES:return "LIMIT"
	if n<32 or data.decode_u32(0) != 0x46546c67 or data.decode_u32(4) != 2 or data.decode_u32(8) != n:
		return "FORMAT"
	var length := data.decode_u32(12)
	var start := length + 28
	if start > n or length > 32*1024*1024 or data.decode_u32(16) != 0x4e4f534a:
		return "FORMAT"
	if data.decode_u32(start-4) != 0x004e4942 or data.decode_u32(start-8) != n-start:
		return "FORMAT"
	var json := JSON.new()
	if json.parse(data.slice(20,start-8).get_string_from_utf8()) != OK:
		return "FORMAT"
	source = dict(json.data)
	var error := _validate(data,start)
	if not error.is_empty():
		return error
	error = _read_roles()
	if not error.is_empty():
		return error
	var clean := {"asset":{"version":"2.0"}, "scene":idx(source.get("scene",0))}
	for key in PARTS:
		if source.has(key):
			clean[key] = source[key].duplicate(true)
	if clean.scene < 0 or clean.scene >= clean.scenes.size():
		return "FORMAT"
	for node in clean.nodes:
		node.erase("extensions")
		node.erase("extras")
		node.erase("camera")
	for material in clean.get("materials",[]):
		var exts := dict(material.get("extensions"))
		for key in exts.keys():
			if key not in ["KHR_materials_unlit","KHR_materials_emissive_strength"]:
				exts.erase(key)
	# Repack to handle VRMC extensionsRequired ourselves, without a global
	# GLTFDocumentExtension that would affect the rest of the game.
	var packed := JSON.stringify(clean,"",false,true).to_utf8_buffer()
	while packed.size()%4:
		packed.append(32)
	var bytes := data.slice(0,20)
	bytes.encode_u32(12,packed.size())
	bytes.append_array(packed)
	bytes.append_array(data.slice(start-8))
	bytes.encode_u32(8,bytes.size())
	_glb = bytes
	return ""

func instantiate_model() -> String:
	# append_from_buffer already creates textures and materials, before
	# generate_scene. Run both after the import thread has been joined.
	if _glb.is_empty() or not Thread.is_main_thread():
		return "GEOMETRY"
	state = GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	state.create_animations = false
	var document := GLTFDocument.new()
	var result := document.append_from_buffer(_glb,"",state)
	_glb = PackedByteArray()
	if result != OK:
		return "GEOMETRY"
	model = document.generate_scene(state) as Node3D
	if not model:
		return "GEOMETRY"
	return ""
