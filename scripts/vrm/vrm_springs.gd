extends RefCounted
## Verlet tail particles constrained to the bind length. Spring centers
## remove the motion of a specified parent; otherwise particles retain
## world-space inertia, including elevator and controller displacement.
const Doc = preload("vrm_document.gd")

class Joint:
	var bone: int
	var center: int
	var parent: int
	var axis: Vector3
	var rest: Transform3D
	var stiffness: float
	var drag: float
	var gravity: Vector3
	var radius: float
	var prev: Vector3
	var pos: Vector3
	var colliders: Array
	var ready := false

class Collider:
	var bone: int
	var a: Vector3
	var b: Vector3
	var radius: float
	var start: Vector3
	var end: Vector3

var segments: Array[Joint] = []
var _colliders: Array[Collider] = []
var _sk: Skeleton3D
var _index := {}
var _reserved := {}
var _legacy := false
var _previous_delta := 0.

func _vec(data: Variant, fallback: Vector3) -> Vector3:
	if data is Array and data.size() >= 3:
		return Vector3(data[0],data[1],data[2])
	if data is Dictionary:
		return Vector3(-float(data.get("x",0)),data.get("y",0),data.get("z",0))
	return fallback

func _bone(id: Variant) -> int:
	return _index.get(Doc.idx(id),-1)

func _collider(bone: int, data: Dictionary) -> int:
	if bone < 0 or data.is_empty() or _colliders.size() >= 2048:
		return -1
	var c := Collider.new()
	c.bone = bone
	c.a = _vec(data.get("offset"),Vector3.ZERO)
	c.b = _vec(data.get("tail"),c.a)
	c.radius = clampf(float(data.get("radius",0.)),0.,1.)
	_colliders.append(c)
	return _colliders.size()-1

func build(doc: Doc, sk: Skeleton3D, index: Dictionary, roles: Dictionary) -> void:
	_sk = sk
	_index = index
	_legacy = doc.legacy
	for id in roles.values():
		_reserved[id] = true
	var ext := Doc.dict(doc.vrm.get("secondaryAnimation")) if _legacy else Doc.dict(doc.source.extensions.get("VRMC_springBone"))
	var ids := []
	for item in Doc.arr(ext.get("colliders")):
		var row := Doc.dict(item)
		var shape := Doc.dict(row.get("shape"))
		ids.append(_collider(_bone(row.get("node")),Doc.dict(shape.get("sphere",shape.get("capsule")))))
	var groups := []
	for item in Doc.arr(ext.get("colliderGroups")):
		var row := Doc.dict(item)
		var group := []
		for shape in Doc.arr(row.get("colliders")):
			var id := -1
			if _legacy:
				id = _collider(_bone(row.get("node")),Doc.dict(shape))
			elif Doc.idx(shape) >= 0 and Doc.idx(shape) < ids.size():
				id = ids[Doc.idx(shape)]
			if id >= 0:
				group.append(_colliders[id])
		groups.append(group)
	for item in Doc.arr(ext.get("boneGroups" if _legacy else "springs")):
		var chain := Doc.dict(item)
		var center := _bone(chain.get("center"))
		var linked := []
		for group in Doc.arr(chain.get("colliderGroups")):
			var id := Doc.idx(group)
			if id >= 0 and id < groups.size():
				for c in groups[id]:
					if linked.size() < 64 and not linked.has(c):
						linked.append(c)
		if _legacy:
			for node in Doc.arr(chain.get("bones")):
				_old_chain(_bone(node),chain,center,linked)
		else:
			var rows := Doc.arr(chain.get("joints"))
			for i in rows.size()-1:
				var row := Doc.dict(rows[i])
				var tip := _bone(Doc.dict(rows[i+1]).get("node"))
				_add(_bone(row.get("node")),tip,row,center,linked)

func _old_chain(bone: int, data: Dictionary, center: int, linked: Array) -> void:
	if bone < 0 or _reserved.has(bone):
		return
	var children := _sk.get_bone_children(bone)
	_add(bone,children[0] if children.size() > 0 else -1,data,center,linked)
	for child in children:
		_old_chain(child,data,center,linked)

func _add(bone: int, tip: int, data: Dictionary, center: int, linked: Array) -> void:
	if bone < 0 or _reserved.has(bone) or segments.size() >= 1024:
		return
	_reserved[bone] = true
	var j := Joint.new()
	j.center = center
	j.bone = bone
	j.parent = _sk.get_bone_parent(bone)
	j.rest = _sk.get_bone_rest(bone)
	var frame := _sk.get_bone_global_rest(bone)
	if tip >= 0:
		j.axis = frame.affine_inverse()*_sk.get_bone_global_rest(tip).origin
	else:
		j.axis = j.rest.basis.inverse()*j.rest.origin.normalized()*.07
	if j.axis.length_squared() < 1.e-8:
		return
	j.stiffness = clampf(float(data.get("stiffness",data.get("stiffiness",1.))),0.,64.)
	j.gravity = _vec(data.get("gravityDir"),Vector3.DOWN)*clampf(float(data.get("gravityPower",0.)),0.,8.)
	j.drag = clampf(float(data.get("dragForce",.4)),0.,1.)
	j.radius = clampf(float(data.get("hitRadius",0.)),0.,.5)
	j.colliders = linked
	segments.append(j)

func advance(delta: float, wind: Vector3, strength: float, seat:Node=null) -> void:
	if segments.is_empty():
		return
	if strength <= .001:
		for j in segments:
			if j.ready:
				_sk.reset_bone_pose(j.bone)
				j.ready = false
		return
	var dt := minf(.0333,delta)
	var transform := _sk.global_transform
	for c in _colliders:
		var space := transform * _sk.get_bone_global_pose(c.bone)
		c.start = space * c.a
		c.end = space * c.b
	var gust := wind.limit_length(20.) * .007
	var centers := {-1:Transform3D.IDENTITY}
	var ratio := clampf(dt/maxf(.001,_previous_delta),.25,2.)
	_previous_delta = dt
	for j in segments:
		if not centers.has(j.center):
			centers[j.center] = transform * _sk.get_bone_global_pose(j.center)
		var ref: Transform3D = centers[j.center]
		var parent := transform if j.parent < 0 else transform*_sk.get_bone_global_pose(j.parent)
		var rest := parent*j.rest
		var root := rest.origin
		var bind := rest.basis*j.axis
		var length := bind.length()
		if length < .0001:
			continue
		var current := ref*j.pos
		var next := root+bind
		if j.ready and current.distance_squared_to(next) < maxf(1.,length*length*9.):
			var inertia := (current-ref*j.prev) * (pow(1.-j.drag,dt*60.)*ratio)
			next = current + inertia + (bind/length*j.stiffness + (j.gravity+gust)*strength)*dt
			next = root+(next-root).normalized()*length
			for c: Collider in j.colliders:
				var near := c.start
				if c.start != c.end:
					near = Geometry3D.get_closest_point_to_segment(next,c.start,c.end)
				var radii := c.radius+j.radius
				if next.distance_squared_to(near) < radii*radii:
					next = near+(next-near).normalized()*radii
					next = root+(next-root).normalized()*length
		else:
			current = next
			j.ready = true
		if seat and seat.amount>.01:
			# Project particles out of the cushion and back, retaining link lengths.
			var s:Dictionary=seat.seat
			var origin:Vector3=seat.floor_point-s.f*seat.slide+Vector3.UP*s.height
			var offset:=next-origin
			var depth:=offset.dot(s.f)
			if absf(offset.dot(s.right))<s.width*.51+j.radius:
				var corrected:=next
				if absf(depth)<s.depth*.52 and offset.y<j.radius and offset.y>-.18:
					corrected.y=origin.y+j.radius
				if s.back>.09 and offset.y>0. and offset.y<.51:
					var bound:float=-s.back-tan(deg_to_rad(s.tilt))*offset.y+j.radius+.022
					if depth<bound and depth>bound-.23:corrected+=s.f*(bound-depth)
				if corrected!=next:
					next=root+(next.lerp(corrected,seat.amount)-root).normalized()*length
		var inv := ref.affine_inverse()
		j.prev = inv*current
		j.pos = inv*next
		var direction := (rest.basis.inverse()*(next-root)).normalized()
		if direction.length_squared() > .99:
			var swing := Quaternion(j.axis.normalized(),direction)
			if strength < 1.:
				swing = Quaternion.IDENTITY.slerp(swing,strength)
			_sk.set_bone_pose_rotation(j.bone,(j.rest.basis.get_rotation_quaternion()*swing).normalized())
