class_name SchoolLightingManager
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
var mobile_limit:=100
var _quality := 2

func _cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x/CELL),floori(pos.z/CELL))

func clear_campus() -> void:
	for light in _area:
		light.visible=false
	for light in _point:
		light.visible=false
	ports.clear()
	for spot in spill:spot.visible=false
	channels.clear()
	scopes.clear()
	bindings.clear()
	emitters.clear()
	transitions.clear()
	initialized=false
	delay=0.
	grid=null
	power=null
	pixels=null
	hum=null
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
		_index(item,rec)
		_fixtures.append(rec)
		var key:=_cell(pos)
		if not _cells.has(key):
			_cells[key]=[]
		_cells[key].append(rec)
	_textures()
	_dirty=true

func build_room_map(rect) -> Texture3D:
	return Transfer.new().build(school,_fixtures,rect)

var grid:ImageTexture
var power:ImageTexture
var pixels:Image
var channels:Dictionary={}
var scopes:Dictionary={}
var emitters:Dictionary={}
var bindings:Dictionary={}
var hour:=12.
var shadows:=true
var shadow_count:=0
var flicker:=true
var dark:=false
var delay:=0.
var transitions:Dictionary={}
var hum:AudioStreamPlayer3D
var sounds:Dictionary={}
var initialized:=false
var late:=false
var ports:Dictionary={}
var _last_probe:=-10.
var spill:Array[SpotLight3D]=[]
var _camera_dir:=Vector3.ZERO

func _index(item:Dictionary,rec:Dictionary)->void:
	var id:String=item.get("circuit",rec.group)
	rec.rotate=item.get("rotate",false)
	rec.uid=item.get("uid",rec.room)
	rec.floor=item.get("floor","0")
	rec.family=item.get("family","led")
	rec.public=item.get("public",false)
	rec.source=rec.group
	rec.group=id
	rec.slot=int(item.get("slot",0))
	rec.kelvin=(3200 if rec.family in ["warm","street"] else 5200)+absi(hash(rec.id))%223-111
	rec.gain_scale*=.975+.05*float(absi(hash(rec.id))%101)/100.
	if rec.family=="exit":rec.color=Color("70ffd5")
	rec.color=rec.color.lerp(Color("ffd499") if rec.kelvin<4000 else Color("f9fbff"),.35)
	if not channels.has(id):
		channels[id]={"id":id,"members":[],"first":rec,"target":0.,"gain":0.,"start":0.,"elapsed":0.,"duration":0.,"lag":0.}
		for key in ["*",rec.building,rec.building+"/"+rec.floor,rec.uid,id]:
			if not scopes.has(key):scopes[key]=[]
			if id not in scopes[key]:scopes[key].append(id)
	channels[id].members.append(rec)
	if rec.family!="exit":
		if not emitters.has(rec.source):emitters[rec.source]=[]
		if id not in emitters[rec.source]:emitters[rec.source].append(id)

func _textures()->void:
	if not RenderingServer.get_rendering_device():return
	var path:="res://assets/schools/"+school+"/grid010.bw"
	if not FileAccess.file_exists(path):return
	var buf:=FileAccess.get_file_as_bytes(path).decompress_dynamic(16000000,FileAccess.COMPRESSION_DEFLATE)
	# Fold four consecutive 384-wide rows per scanline on Mobile. Same bytes, no copy.
	var compact:=RenderingServer.get_current_rendering_method()=="mobile"
	grid=ImageTexture.create_from_image(Image.create_from_data(1536 if compact else 384,2880 if compact else 11520,false,Image.FORMAT_RGB8,buf))
	pixels=Image.create(2048,1,false,Image.FORMAT_R8)
	pixels.fill(Color.BLACK)
	power=ImageTexture.create_from_image(pixels)

func set_override(kind:String,id:String,mode:int)->void:
	if school.is_empty() or id.is_empty():return
	var data:Dictionary=_storage[school]
	if kind in ["room","building"]:
		if mode==0:data[kind].erase(id)
		else:data[kind][id]=mode
	for key in scopes.get(id,emitters.get(id,[])):
		var c:Dictionary=channels[key]
		if c.first.family=="exit" and id!=key:continue
		if mode==0:data.group.erase(key)
		else:data.group[key]=mode
		_schedule(c,false)
	_dirty=true

func reset_overrides()->void:
	if school.is_empty():return
	_storage[school]={"room":{},"group":{},"building":{}}
	_dirty=true

func _gain(rec:Dictionary)->float:
	var manual:Dictionary=_storage[school].group
	if manual.has(rec.group):
		var level=manual[rec.group]
		return clampf(level,0.,1.) if level is float else float(level==1)
	if rec.family=="exit" or rec.family=="car":return 1.
	if rec.outdoor:return float(dark and _street)
	if _global_mode!=0:return float(_global_mode==1)
	if late:return .48 if rec.public and ("Landing" in rec.room or "tair" in rec.room) else 0.
	if rec.public:return .88 if dark else .22
	return clampf(rec.native_gain,.0,1.) if hour>=6.5 and hour<18.5 else 0.

func group_state(key:String)->bool:
	for id in scopes.get(key,emitters.get(key,[])):
		var c:Dictionary=channels[id]
		if c.first.family=="exit" and id!=key:continue
		if c.target>.01:return true
	return false

func _schedule(c:Dictionary,automatic:bool)->void:
	var rec:Dictionary=c.first
	var target:=_gain(rec)
	if initialized and is_equal_approx(c.target,target):return
	c.start=c.gain
	c.target=target
	c.elapsed=0.
	c.lag=.036*(int(rec.slot)%4) if rec.lofty and target>0 else 0.
	c.duration=1.65 if automatic else (.38 if rec.family=="warm" else (.32 if target>0 and rec.family=="tube" else .085))
	if not initialized:
		c.gain=target
		_commit(c)
	else:
		transitions[c.id]=c
		if not automatic:_sound(rec,target>0.)

func _commit(c:Dictionary)->void:
	for rec in c.members:
		rec.gain=c.gain
		if rec.has("housing"):rec.housing.emission_energy_multiplier=c.gain*1.6
		if rec.has("car_light"):
			rec.car_light.light_energy=1.78*c.gain
			if rec.has("car_panel"):rec.car_panel.set_shader_parameter("lamp_gain",c.gain)
	if pixels:pixels.set_pixel(c.first.slot,0,Color(c.gain,0,0))

func _refresh_gains()->void:
	if school.is_empty():return
	for c in channels.values():_schedule(c,true)
	initialized=true
	for src in _source_colors:
		var ids:Array=emitters.get(src.group,[])
		if ids.is_empty() or src.fixed:continue
		src.ids=ids
		src.material.set_shader_parameter("split_lamp",ids.size()>1)
	_count=_source_colors.size()
	_publish()

func _publish()->void:
	if power:power.update(pixels)
	for src in _source_colors:
		if src.has("ids"):
			var gain:float=channels[src.ids[0]].gain
			if src.get("last",-1.)!=gain:
				src.material.set_shader_parameter("lamp_gain",gain)
				src.last=gain

func _advance(dt:float)->void:
	if transitions.is_empty():return
	for key in transitions.keys():
		var c:Dictionary=transitions[key]
		c.elapsed+=dt
		var u:=clampf((c.elapsed-c.lag)/c.duration,0.,1.)
		var t:=smoothstep(0.,1.,u)
		if flicker and c.first.family=="tube" and c.duration<.5 and c.target>c.start:
			t=clampf(t+.27*exp(-pow((u-.32)*16.,2.))-.21*exp(-pow((u-.52)*11.,2.)),0.,1.)
		c.gain=c.target if u>=1. else lerpf(c.start,c.target,t)
		_commit(c)
		if u>=1.:transitions.erase(key)
	_publish()

func _sound(rec:Dictionary,on:bool)->void:
	var host=get_parent()._host
	if not host or not is_instance_valid(host.audio_mix.sources):return
	if host.audio_mix.field.eye.distance_squared_to(rec.car_light.global_position if rec.has("car_light") else rec.pos)>180:return
	var at:Vector3=rec.car_light.global_position if rec.has("car_light") else rec.pos
	var s=host.audio_mix.shot("switch",at,-13.,"Interaction",.54 if rec.lofty else .78)
	if s and on and rec.family=="tube":
		s.stream=_wave(false)
		s.play()

func _wave(loop:bool)->AudioStreamWAV:
	if sounds.has(loop):return sounds[loop]
	var clip:=AudioStreamWAV.new()
	clip.mix_rate=24000
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	var data:=PackedByteArray()
	var n:=12000 if loop else 8400
	data.resize(n*2)
	for j in n:
		var t:=float(j)/24000.
		var y:=sin(TAU*100*t)+.32*sin(TAU*200*t)+.14*sin(TAU*400*t)
		if not loop:y=(y*.52+sin(TAU*(810.-420.*t)*t)*.42)*sin(PI*j/n)*exp(-t*5.)
		data.encode_s16(j*2,roundi(y*13000))
	clip.data=data
	if loop:
		clip.loop_mode=AudioStreamWAV.LOOP_FORWARD
		clip.loop_end=n
	sounds[loop]=clip
	return clip

func _buzz(camera:Vector3,candidates:Array)->void:
	var host=get_parent()._host
	if not host or host.manager.loading or not is_instance_valid(host.audio_mix.sources):return
	var mixer=host.audio_mix
	for row in candidates:
		var f:Dictionary=row[1]
		if row[0]>60:break
		if f.family!="tube" or f.gain<.05:continue
		if not is_instance_valid(hum):
			hum=mixer.spatial("ballast","Interaction",f.pos,8.)
			hum.stream=_wave(true)
			hum.play()
		hum.position=f.pos
		hum.bus="Interaction" if mixer.cast(camera,f.pos.move_toward(camera,.22)).is_empty() else "BehindWall"
		hum.volume_db=-39.+linear_to_db(f.gain)
		return
	if is_instance_valid(hum):
		hum.stop()
		hum.queue_free()
		hum=null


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
		rect.area_size=Vector2(side,.18 if rec.family in ["tube","board"] else clampf(side*.62,.075,2.8))
		if rec.rotate:rect.area_size=Vector2(rect.area_size.y,rect.area_size.x)
		rect.area_range=radius
		var axis:Vector3 = rec.axis
		rect.basis=Basis.looking_at(axis,Vector3.BACK if absf(axis.y)>.92 else Vector3.UP)
		light=rect
	else:
		var point:=_point[slot] if slot<_point.size() else _new_light(false) as OmniLight3D
		point.omni_range=radius
		light=point
	light.shadow_enabled=shadows and shadow_count<[1,3,5][_quality] and rec.pos.distance_squared_to(_last_pos)<92. and rec.family!="exit"
	if light.shadow_enabled:
		shadow_count+=1
		light.shadow_bias=.035
		light.shadow_normal_bias=.18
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
	late=hour>=22. or hour<5.5
	var wants_dark:=_day<(.62 if dark else .41) or cloud>.91
	if wants_dark!=dark:
		delay+=delta
		if delay>2. or not initialized:
			dark=wants_dark
			delay=0.
	else:delay=0.
	var sample:=str([dark,late,hour>=6.5 and hour<18.5,street,_global_mode,_quality,shadows])
	if sample!=_signature or _count!=_source_colors.size():
		_signature=sample
		_dirty=true
	if _dirty or force:_refresh_gains()
	var changing:=not transitions.is_empty()
	_advance(delta)
	var view:=get_viewport().get_camera_3d()
	var facing:Vector3=-view.global_basis.z if view else Vector3.FORWARD
	if not (force or _dirty or changing or (_time_since>.175 and (camera.distance_squared_to(_last_pos)>.22 or facing.dot(_camera_dir)<.965 or _time_since>.62))):return
	_camera_dir=facing
	shadow_count=0
	_dirty=false
	_time_since=0.
	_last_pos=camera
	var now:=Time.get_ticks_msec()*.001
	var probe:=now-_last_probe>.24
	if probe:_last_probe=now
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
					var weight:=1. if facing.dot(rel.normalized())>-.25 or d2<22. else 1.9
					if probe and d2<260. and not rec.outdoor:
						var ray:=PhysicsRayQueryParameters3D.create(camera,rec.pos.move_toward(camera,.23),1|16)
						rec.hidden=not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
					if rec.get("hidden",false):weight*=2.25
					candidates.append([weight*d2/(1.+sqrt(rec.base)*.028),rec,att])
	candidates.sort_custom(func(a,b):return a[0]<b[0])
	_buzz(camera,candidates)
	var spill_count:=_spill(camera)
	var a_count:=0
	var p_count:=0
	var limit:int=mini(mobile_limit,LEVELS[_quality])-spill_count
	for i in mini(candidates.size(),limit):
		var row:Array=candidates[i]
		if candidates.size()>limit:
			row[2]*=1.-smoothstep(limit*.78,limit,float(i))
		if row[1].is_area:
			_apply(row[1],a_count,row[2])
			a_count+=1
		else:
			_apply(row[1],p_count,row[2])
			p_count+=1
	for i in range(a_count,_area.size()):_area[i].visible=false
	for i in range(p_count,_point.size()):_point[i].visible=false
	active_count=a_count+p_count+spill_count

func control(scope:String,mode:int)->void:
	var state:Dictionary=_storage[school]
	if scope=="*":
		state.building.clear()
		state.room.clear()
	for key in scopes.get(scope,[]):
		var c:Dictionary=channels[key]
		if c.first.family=="exit" and scope!=key:continue
		if mode==0:state.group.erase(key)
		elif mode==1:state.group[key]=float(c.gain)
		else:state.group[key]=mode-1
		_schedule(c,mode==0)
	_dirty=true

func connect_devices(campus:Node)->void:
	for key in campus.motion.groups:
		var g:Dictionary=campus.motion.groups[key]
		if g.kind in ["curtain","window","door"]:
			var uid:String="/".join(campus.data.rooms[int(g.room)])
			if scopes.has(uid):
				if not ports.has(uid):ports[uid]={"curtain":[],"window":[],"door":[]}
				ports[uid][g.kind].append(g)
		if g.kind!="light":continue
		for id in scopes.get(g.group,[]):
			if channels[id].first.family=="exit":continue
			if not bindings.has(id):bindings[id]=[]
			bindings[id].append(key)
	for uid in ports:
		var room:Dictionary=ports[uid]
		var center:=Vector3.ZERO
		room.sources=[]
		for id in scopes[uid]:
			var c:Dictionary=channels[id]
			if c.first.family=="exit" or c.first.outdoor:continue
			for f in c.members:
				room.sources.append(f)
				center+=f.pos
		room.center=center/maxi(1,room.sources.size())
	for rec in _fixtures:
		if not rec.id.ends_with(".retrofit"):continue
		var mesh:=BoxMesh.new()
		mesh.size=Vector3(1.2,.085,.27)
		var node:=MeshInstance3D.new()
		node.mesh=mesh
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=Color("dfdfdc")
		mat.emission_enabled=true
		mat.emission=Color("f6fdff")
		mat.emission_energy_multiplier=rec.gain*1.6
		rec.housing=mat
		node.material_override=mat
		node.position=rec.pos+Vector3.UP*.12
		campus.add_child(node)
	if campus.lifts:
		for key in campus.lifts.cars:
			var lamp:Light3D=campus.lifts.panels._lights[key]
			var b:String=campus.lifts.cars[key].data.block
			var uid:=b+"/Lift/"+str(key)
			var rec:={"family":"car","group":uid+"/car","uid":uid,"building":b,"room":str(key),"floor":"Lift","kelvin":3800,"slot":1900+campus.lifts.cars.keys().find(key),"car_light":lamp,"gain":1.,"pos":lamp.global_position,"lofty":false}
			_index({"family":"car","uid":uid,"floor":"Lift","slot":rec.slot},rec.merged({"id":uid,"gain_scale":1.,"color":Color.WHITE}))
			var c:Dictionary=channels[uid+"/car"]
			var handle:Array=campus.handles.get(campus.lifts.cars[key].data.name,[])
			if not handle.is_empty() and handle[1]<0:
				var mesh:MeshInstance3D=handle[0]
				for j in mesh.mesh.get_surface_count():
					var mat:Material=mesh.get_active_material(j)
					if mat and mat.resource_name.ends_with("/PanelGlass"):
						var copy:=mat.duplicate() as ShaderMaterial
						copy.set_shader_parameter("mapped_tube",false)
						mesh.set_surface_override_material(j,copy)
						c.first.car_panel=copy
			c.target=_gain(c.first)
			c.gain=c.target
			_commit(c)
	_dirty=true

# Secondary spill is limited to two apertures, paid out of the same light budget.
func _spill(camera:Vector3)->int:
	var choices:=[]
	for uid in ports:
		var room:Dictionary=ports[uid]
		var power_sum:=0.
		var inside:Vector3=room.center
		if camera.distance_squared_to(inside)>576.:continue
		var count:int=room.sources.size()
		for f in room.sources:power_sum+=f.gain
		if count==0 or power_sum<.01:continue
		for kind in ["door","window"]:
			for opening in room[kind]:
				var p:Vector3=opening.center
				var dist:=p.distance_squared_to(camera)
				if dist>324.:continue
				var trans:float=opening.value if kind=="door" else .61+.3*opening.value
				if kind=="window":
					var rate:=1.
					for cloth in room.curtain:
						if cloth.center.distance_squared_to(p)<9.:
							rate=minf(rate,lerpf(.11 if "Blind" in cloth.group else .24,1.,cloth.value))
					trans*=rate
				if trans<.02:continue
				var n:Vector3=opening.parts[0].origin.basis.z.normalized()
				if absf(n.y)>.5:continue
				if n.dot(p-inside)<0:n=-n
				var intensity:float=trans*power_sum/count*(1.-smoothstep(10.,18.,sqrt(dist)))
				choices.append([dist/maxf(.01,intensity),p,n,intensity,kind])
	choices.sort_custom(func(a,b):return a[0]<b[0])
	var taken:=[]
	for row in choices:
		if taken.size()>=(2 if _quality>0 else 1):break
		if taken.size() and taken[0].distance_squared_to(row[1])<3.:continue
		if spill.size()<=taken.size():
			var node:=SpotLight3D.new()
			node.light_bake_mode=Light3D.BAKE_DISABLED
			node.light_color=Color("ffe6c6")
			node.spot_angle=54.
			node.spot_angle_attenuation=1.35
			node.light_specular=.65
			add_child(node)
			spill.append(node)
		var light:=spill[taken.size()]
		light.visible=true
		light.position=row[1]+row[2]*.15
		light.basis=Basis.looking_at((row[2]+Vector3.DOWN*.68).normalized(),Vector3.UP)
		light.spot_range=7.2 if row[4]=="window" else 3.9
		light.light_energy=1.24*row[3]
		light.shadow_enabled=shadows and shadow_count<[0,1,1][_quality]
		if light.shadow_enabled:shadow_count+=1
		taken.append(row[1])
	for j in range(taken.size(),spill.size()):spill[j].visible=false
	return taken.size()
