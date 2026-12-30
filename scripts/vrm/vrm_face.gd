extends RefCounted
## Resolve morph targets by glTF node (1.0) or mesh (0.x). Evaluate all
## expressions together, including overrides, before committing each channel.
const Doc = preload("vrm_document.gd")
const Toon = preload("mtoon.gd")
const ALIAS := {"joy":"happy","sorrow":"sad","fun":"relaxed","a":"aa","i":"ih",
	"u":"ou","e":"ee","o":"oh","blink_l":"blinkLeft","blink_r":"blinkRight",
	"lookleft":"lookLeft","lookright":"lookRight","lookup":"lookUp","lookdown":"lookDown"}
const MATERIALS := {"color":"lit","_Color":"lit","emissionColor":"glow","_EmissionColor":"glow",
	"shadeColor":"shade","_ShadeColor":"shade","rimColor":"rim","_RimColor":"rim",
	"outlineColor":"ink","_OutlineColor":"ink","matcapColor":"cap","_MainTex_ST":"uv_transform"}

var expressions := {}
var _manual := {}
var _channels: Array = []
var _sk: Skeleton3D
var _bones := {}
var _look := {}
var _by_morph := false
var _blink := 1.9
var _rng := RandomNumberGenerator.new()
var _angles := Vector2.ZERO
var _head_last := Quaternion.IDENTITY
var _head_base := Quaternion.IDENTITY
var _has_head := false

func build(doc: Doc, sk: Skeleton3D, bones: Dictionary, nodes: Dictionary, materials: Dictionary) -> void:
	_sk = sk
	_bones = bones
	_rng.randomize()
	var meshes := {}
	for key in nodes:
		var index := int(doc.source.nodes[key].mesh)
		if not meshes.has(index):
			meshes[index] = []
		meshes[index].append(nodes[key])
	var by_name := {}
	for index in materials:
		by_name[doc.source.materials[index].get("name","")] = index
	var defs := {}
	if doc.legacy:
		var master := Doc.dict(doc.vrm.get("blendShapeMaster"))
		for item in Doc.arr(master.get("blendShapeGroups")):
			var group := Doc.dict(item)
			var preset := str(group.get("presetName","unknown")).to_lower()
			var key := str(group.get("name","")) if preset in ["unknown",""] else str(ALIAS.get(preset,preset))
			defs[key] = group
		_look = Doc.dict(doc.vrm.get("firstPerson"))
		_by_morph = _look.get("lookAtTypeName","Bone") == "BlendShape"
	else:
		var groups := Doc.dict(doc.vrm.get("expressions"))
		defs = Doc.dict(groups.get("preset")).duplicate()
		defs.merge(Doc.dict(groups.get("custom")))
		_look = Doc.dict(doc.vrm.get("lookAt"))
		_by_morph = _look.get("type") == "expression"
	var channels := {}
	for key in defs:
		var d := Doc.dict(defs[key])
		var links := {}
		for item in Doc.arr(d.get("morphTargetBinds",d.get("binds"))):
			var row := Doc.dict(item)
			var targets: Array = meshes.get(Doc.idx(row.get("mesh")),[]) if doc.legacy else [nodes.get(Doc.idx(row.get("node")))]
			for node: MeshInstance3D in targets:
				var index := Doc.idx(row.get("index"))
				if not node or index < 0 or index >= node.get_blend_shape_count():
					continue
				var id := _channel(channels,node,index,node.get_blend_shape_value(index))
				links[id] = float(row.get("weight",1.)) * (.01 if doc.legacy else 1.)
		for item in Doc.arr(d.get("materialColorBinds",d.get("materialValues"))) + Doc.arr(d.get("textureTransformBinds")):
			var row := Doc.dict(item)
			var index := Doc.idx(row.get("material",by_name.get(row.get("materialName",""))))
			var mat: ShaderMaterial = materials.get(index)
			var prop: String = MATERIALS.get(row.get("type",row.get("propertyName","_MainTex_ST")),"")
			if not mat or prop.is_empty():
				continue
			if prop == "ink":
				mat = mat.next_pass as ShaderMaterial
			if not mat:
				continue
			var base: Vector4 = mat.get_shader_parameter(prop)
			var target := Toon.v4(row.get("targetValue"),base)
			if prop == "uv_transform" and not doc.legacy:
				target = Toon.v4(Doc.arr(row.get("scale"))+Doc.arr(row.get("offset")),base)
			var id := _channel(channels,mat,prop,base)
			links[id] = target-base
		expressions[key] = {"links":links,"binary":bool(d.get("isBinary",false)),
			"blink":d.get("overrideBlink","none"),"look":d.get("overrideLookAt","none")}

func _channel(ids: Dictionary, node: Object, prop: Variant, base: Variant) -> int:
	var key := [node,prop]
	if not ids.has(key):
		ids[key] = _channels.size()
		_channels.append({"node":node,"prop":prop,"base":base,"value":base})
	return ids[key]

func set_expression(key: String, value: float) -> void:
	key = ALIAS.get(key,key)
	if expressions.has(key):
		_manual[key] = clampf(value,0.,1.)

func _map(degrees: float, suffix: String, fallback: float) -> float:
	var profile := Doc.dict(_look.get("rangeMap"+suffix,_look.get("lookAt"+suffix)))
	var max_in := maxf(.01,float(profile.get("inputMaxValue",profile.get("xRange",90.))))
	return float(profile.get("outputScale",profile.get("yRange",fallback))) * clampf(absf(degrees)/max_in,0.,1.)

func _orient(id: int, rest: Quaternion, parent_to_avatar: Basis, angles: Vector2) -> void:
	var delta := Basis.from_euler(Vector3(angles.y,angles.x,0.))
	var local := parent_to_avatar.transposed() * delta * parent_to_avatar
	_sk.set_bone_pose_rotation(id,(local.get_rotation_quaternion()*rest).normalized())

func animate(dt: float, look: Vector3, avatar: Basis) -> void:
	var target := look.normalized()
	var yaw := clampf(atan2(-target.x,-target.z),-.95,.95) if look.length_squared() > .01 else 0.
	var pitch := clampf(asin(clampf(target.y,-1.,1.)),-.54,.46)
	_angles = _angles.lerp(Vector2(yaw,pitch),1.-exp(-dt*9.))
	var head: int = _bones.head
	var base := _sk.get_bone_pose_rotation(head)
	# Preview may have no upstream animation. Do not re-add last frame's
	# gaze in that case. During locomotion the freshly retargeted pose wins.
	if _has_head and base.is_equal_approx(_head_last):
		base = _head_base
	_head_base = base
	var rel := (avatar.inverse()*_sk.global_basis).orthonormalized()
	var parent := _sk.get_bone_parent(head)
	var parent_rot := _sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	_orient(head,base,rel*parent_rot,_angles*.41)
	_head_last = _sk.get_bone_pose_rotation(head)
	_has_head = true
	var weights := _manual.duplicate()
	var blink_mix := 1.
	var look_mix := 1.
	for key in _manual:
		var rule: Dictionary = expressions[key]
		var w: float = weights[key]
		if rule.binary:
			w = roundf(w)
		if rule.blink == "block" and w > 0.:
			blink_mix = 0.
		elif rule.blink == "blend":
			blink_mix -= w
		if rule.look == "block" and w > 0.:
			look_mix = 0.
		elif rule.look == "blend":
			look_mix -= w
	var horizontal := rad_to_deg(_angles.x) * maxf(0.,look_mix)
	var vertical := rad_to_deg(_angles.y) * maxf(0.,look_mix)
	var vert := "VerticalUp" if vertical > 0. else "VerticalDown"
	if _by_morph:
		weights["lookLeft" if horizontal > 0. else "lookRight"] = _map(horizontal,"HorizontalOuter",1.)
		weights["lookUp" if vertical > 0. else "lookDown"] = _map(vertical,vert,1.)
	else:
		for side in ["leftEye","rightEye"]:
			if not _bones.has(side):
				continue
			var eye: int = _bones[side]
			var outer: bool = (side == "leftEye") == (horizontal > 0.)
			var angle_x := signf(horizontal)*_map(horizontal,"HorizontalOuter" if outer else "HorizontalInner",18.)
			var angle_y := signf(vertical)*_map(vertical,vert,14.)
			var p := _sk.get_bone_parent(eye)
			if p >= 0:
				var basis := rel*_sk.get_bone_global_pose(p).basis.orthonormalized()
				_orient(eye,_sk.get_bone_rest(eye).basis.get_rotation_quaternion(),basis,Vector2(deg_to_rad(angle_x),deg_to_rad(angle_y)))
	_blink -= dt
	if _blink < -.165:
		_blink = _rng.randf_range(2.1,5.6)
	var close := smoothstep(0.,.065,-_blink)*(1.-smoothstep(.072,.165,-_blink))*maxf(0.,blink_mix)
	if close > 0.:
		for key in (["blink"] if expressions.has("blink") else ["blinkLeft","blinkRight"]):
			weights[key] = maxf(weights.get(key,0.),close)
	for slot in _channels:
		slot.value = slot.base
	for key in weights:
		if not expressions.has(key):
			continue
		var rule: Dictionary = expressions[key]
		var w := clampf(weights[key],0.,1.)
		if rule.binary:
			w = roundf(w)
		for id in rule.links:
			_channels[id].value += rule.links[id]*w
	for slot in _channels:
		if slot.node is MeshInstance3D:
			slot.node.set_blend_shape_value(slot.prop,clampf(slot.value,0.,1.))
		else:
			slot.node.set_shader_parameter(slot.prop,slot.value)
			if slot.node.next_pass and slot.prop in ["lit","uv_transform"]:
				slot.node.next_pass.set_shader_parameter(slot.prop,slot.value)
