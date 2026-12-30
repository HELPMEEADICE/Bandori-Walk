extends Node3D
## Current campus fixtures are binned once in 12 m cells; the light pool is bounded.
## Cycles area sources use Godot 4.7 AreaLight3D. Only point fixtures use OmniLight3D.
const Transfer = preload("res://scripts/rendering/room_transfer.gd")
const CELL := 12.
const OUTDOOR_LIMIT := 38.
const INDOOR_LIMIT := 24.
const LEVELS := [24, 42, 68]
var school := ""
var active_count := 0
var _storage := {}
var _registered := {}
var _fixtures: Array[Dictionary] = []
var _source_colors: Array[Dictionary] = []
var _cells: Dictionary = {}
var _area: Array[AreaLight3D] = []
var _point: Array[OmniLight3D] = []
var _last_pos := Vector3(9999.,9999.,9999.)
var _signature := ""
var _count := 0
var _time_since := 0.
var _dirty := true

var _street := true
var _day := 1.
var _global_mode := 0
var _outside_factor := 0.
var _quality := 2

func _cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x/CELL),floori(pos.z/CELL))

func clear_campus() -> void:
	for light in _area:
		light.visible=false
	for light in _point:
		light.visible=false
	_registered.clear()
	_cells.clear()
	_fixtures.clear()
	_source_colors=[]
	active_count=0
	_signature=""
	_last_pos=Vector3(9999.,9999.,9999.)
	_count=0
	school=""
	_dirty=true

func set_campus(which: String, lights: Array, materials: Array[Dictionary]) -> void:
	clear_campus()
	school=which
	_source_colors=materials
	if not _storage.has(school):
		_storage[school]={"group":{},"room":{},"building":{}}
	for item in lights:
		if str(item.get("kind","AREA"))=="SUN":
			continue
		var p=item.get("pos",[0.,0.,0.])
		var pos := Vector3(p[0],p[1],p[2])
		var c=item.get("color",[1.,.91,.78])
		var direction=item.get("axis",[0.,-1.,0.])
		var axis:=Vector3(direction[0],direction[1],direction[2])
		if axis.length_squared()<.001:
			axis=Vector3.DOWN
		var energy := maxf(0.,float(item.get("energy",44.)))
		var restored := maxf(0.,float(item.get("base",energy)))
		if restored < .01:
			restored=44.
		var group:=str(item.get("group",""))
		if group.is_empty():
			group=str(item.get("id",_fixtures.size()))
		var rec := {
			"id": str(item.get("id",_fixtures.size())),
			"pos":pos,
			"group":group,
			"building": str(item.get("building","")),
			"room": str(item.get("room","")),
			"lofty": str(item.get("building","")) in ["Gym","Hall","G","H","Pool","P"] and float(item.get("size",1.))>1.35,
			"outdoor": bool(item.get("outdoor",false)),
			"color":Color(float(c[0]),float(c[1]),float(c[2])).linear_to_srgb(),
			"is_area": str(item.get("kind","AREA"))=="AREA",
			"size":clampf(float(item.get("size",1.)),.08,8.),
			"axis":axis.normalized(),
			"base":restored,
			"native_gain":clampf(energy/restored,0.,1.5),
			"gain":0.
		}
		# Converted emitter families. White area lighting in the source is strongly
		# warmed by multi-bounce timber courts. Simulate this locally, never as a
		# global screen tint. Skylights, sports pools and auditoria have separate gains.
		rec.gain_scale=1.
		rec.range_scale=1.
		var shift:=Color.WHITE
		if not rec.outdoor:
			if school=="hanasakigawa":
				if rec.building=="Gym":
					rec.gain_scale=1.97
					shift=Color(1.,.792,.342)
				elif rec.building=="Hall":
					rec.gain_scale=1.36
					shift=Color(1.,.705,.387)
				elif rec.id.contains(".Fill."):
					rec.gain_scale=1.27
					shift=Color(1.,.80,.53)
				elif rec.id.contains("Fluorescent"):
					rec.gain_scale=1.49
			elif school=="haneoka":
				if rec.building=="Gym" and rec.lofty:
					rec.gain_scale=5.81
					rec.range_scale=1.37
					shift=Color(1.,.533,.22)
				elif rec.building=="Hall":
					rec.gain_scale=.91
					shift=Color(1.,.785,.534)
				elif rec.building=="Pool":rec.gain_scale=1.76
				elif rec.id.contains("Fluorescent"):
					rec.gain_scale=1.37
					shift=Color(1.,.955,.82)
			elif school=="tsukinomori":
				if rec.building=="G":
					rec.gain_scale=1.46
					shift=Color(1.,.871,.674)
				elif rec.building=="P":rec.gain_scale=.68
				elif rec.building=="H":rec.gain_scale=1.85
				elif rec.building=="D" and rec.id.contains("Downlight"):
					rec.gain_scale=1.76
					shift=Color(1.,.88,.68)
				elif rec.id.contains("GenkanLight"):
					rec.gain_scale=3.13
					rec.range_scale=1.24
					shift=Color(1.,.68,.37)
				elif rec.id.contains("Batten") and energy>10.:
					rec.gain_scale=1.62
					shift=Color(1.,.91,.57)
			rec.color=(rec.color.srgb_to_linear()*shift).linear_to_srgb()
		if not _registered.has(group):
			_registered[group]=rec
		_fixtures.append(rec)
		var key:=_cell(pos)
		if not _cells.has(key):
			_cells[key]=[]
		_cells[key].append(rec)
	_dirty=true

func build_room_map(rect) -> Texture3D:
	return Transfer.new().build(school,_fixtures,rect)

func set_override(kind: String, id: String, mode: int) -> void:
	if id.is_empty() or school.is_empty() or not _storage[school].has(kind):
		return
	if mode==0:
		_storage[school][kind].erase(id)
	else:
		_storage[school][kind][id]=clampi(mode,1,2)
	_dirty=true
	_refresh_gains()

func reset_overrides() -> void:
	if school.is_empty():return
	_storage[school]={"room":{},"group":{},"building":{}}
	_dirty=true
	_refresh_gains()

func _resolve(rec: Dictionary) -> int:
	var overrides: Dictionary = _storage[school]
	for key in ["group","room","building"]:
		var id: String = rec[key]
		if not id.is_empty() and overrides[key].has(id):
			return int(overrides[key][id])
	if rec.outdoor:
		return 0 if _street else 2
	return _global_mode

func group_state(group: String) -> bool:
	if _registered.has(group):
		var f: Dictionary = _registered[group]
		return _gain(f)>.015
	if not school.is_empty():
		for src in _source_colors:
			if src.group==group:return _gain(src)>.015
		var overrides: Dictionary = _storage[school].group
		if overrides.has(group):return int(overrides[group])==1
	return false

func _gain(rec: Dictionary) -> float:
	var policy:=_resolve(rec)
	if policy==1:return 1.
	if policy==2:return 0.
	if rec.outdoor:
		return _outside_factor
	var native: float=rec.native_gain
	if native<.01:
		var zone:=str(rec.room)
		var passage:bool=zone.is_empty() or "orridor" in zone or "tair" in zone or zone=="Global"
		var enabled:bool=passage or absi(hash(zone))%4==0
		return _outside_factor*.68 if enabled else 0.
	return lerpf(1.,native,_day)

func _refresh_gains() -> void:
	if school.is_empty():return
	for rec in _fixtures:
		rec.gain=_gain(rec)
	for src in _source_colors:
		var source: Dictionary = _registered.get(src.group,src)
		var strength := _gain(source)
		if src.fixed:
			strength=1.
		elif source!=src and src.native_gain>0. and not src.outdoor and _resolve(source)==0:
			strength=lerpf(1.,float(src.native_gain),_day)
		src.material.set_shader_parameter("lamp_gain",strength)
	_count=_source_colors.size()

func _new_light(area: bool) -> Light3D:
	var light: Light3D
	if area:
		var rect:=AreaLight3D.new()
		rect.area_normalize_energy=true
		rect.area_attenuation=1.8
		_area.append(rect)
		light=rect
	else:
		var point:=OmniLight3D.new()
		point.omni_attenuation=1.83
		_point.append(point)
		light=point
	light.visible=false
	light.shadow_enabled=false
	light.light_bake_mode=Light3D.BAKE_DISABLED
	light.light_specular=.74 if area else .57
	add_child(light)
	return light

func _apply(rec: Dictionary, slot: int, fade: float) -> void:
	var light: Light3D
	var watts: float=rec.base
	var radius:=clampf(3.+sqrt(watts)*.31,3.5,9.5)
	if rec.outdoor: radius*=1.33
	elif rec.lofty: radius=clampf(7.+sqrt(watts)*.44,11.,21.)
	radius*=float(rec.range_scale)
	if rec.is_area:
		var rect:=_area[slot] if slot<_area.size() else _new_light(true) as AreaLight3D
		var side:float=rec.size
		rect.area_size=Vector2(side,clampf(side*.62,.075,2.8))
		rect.area_range=radius
		var axis:Vector3 = rec.axis
		rect.basis=Basis.looking_at(axis,Vector3.BACK if absf(axis.y)>.92 else Vector3.UP)
		light=rect
	else:
		var point:=_point[slot] if slot<_point.size() else _new_light(false) as OmniLight3D
		point.omni_range=radius
		light=point
	light.position=rec.pos
	light.light_color=rec.color
	var gain:float=.053 if rec.is_area else .078
	gain*=float(rec.gain_scale)
	light.light_energy=clampf(watts*gain,.23,108. if rec.lofty else 29.)*fade*float(rec.gain)
	light.visible=true

func tick(camera: Vector3, delta: float, day: float, cloud: float, indoor_mode: int, street: bool, quality: int, force: bool=false) -> void:
	if school.is_empty():return
	_time_since+=delta
	_global_mode=clampi(indoor_mode,0,2)
	_street=street
	_quality=clampi(quality,0,2)
	_day=clampf(day*(1.-.45*cloud*cloud),0.,1.)
	_outside_factor=1.-smoothstep(.21,.66,_day)
	var sample:="%d/%d/%d/%d/%d"%[roundi(_day*56),_global_mode,int(_street),_quality,_source_colors.size()]
	if sample!=_signature or _count!=_source_colors.size():
		_signature=sample
		_dirty=true
	if not (force or _dirty or (_time_since>.185 and camera.distance_squared_to(_last_pos)>.36)):
		return
	if _dirty or force:_refresh_gains()
	_dirty=false
	_time_since=0.
	_last_pos=camera
	var origin:=_cell(camera)
	var candidates:Array=[]
	for i in range(-4,5):
		for j in range(-4,5):
			var key:=origin+Vector2i(i,j)
			for rec in _cells.get(key,[]):
				if rec.gain<.002:continue
				var rel:Vector3=rec.pos-camera
				if not rec.outdoor:
					rel.y*=1.09 if rec.lofty else 1.9
				var d2:=rel.length_squared()
				var radius:=OUTDOOR_LIMIT if rec.outdoor or rec.lofty else INDOOR_LIMIT
				if d2<radius*radius:
					var att:=1.-smoothstep(radius*.58,radius,sqrt(d2))
					candidates.append([d2/(1.+sqrt(rec.base)*.028),rec,att])
	candidates.sort_custom(func(a,b):return a[0]<b[0])
	var a_count:=0
	var p_count:=0
	for i in mini(candidates.size(),LEVELS[_quality]):
		var row:Array=candidates[i]
		if row[1].is_area:
			_apply(row[1],a_count,row[2])
			a_count+=1
		else:
			_apply(row[1],p_count,row[2])
			p_count+=1
	for i in range(a_count,_area.size()):_area[i].visible=false
	for i in range(p_count,_point.size()):_point[i].visible=false
	active_count=a_count+p_count
