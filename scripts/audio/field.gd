extends Node
const Geo=preload("res://scripts/world/geometry.gd")
# size, wet, damping
const PROFILES={
	"outside":[.18,.018,.82],"court":[.48,.115,.52],"field":[.14,.008,.92],
	"class":[.49,.19,.63],"music":[.67,.155,.78],"hall":[.94,.38,.45],
	"gym":[.97,.45,.26],"corridor":[.76,.32,.37],"stairs":[.82,.39,.24],
	"lift":[.24,.18,.28],"eaves":[.39,.092,.48]}
var mix
var layers={}
var target={}
var eye:=Vector3.ZERO
var zone:="outside"
var opening:=0.
var cutoff:=19000.
var elapsed:=0.
var scan:=0.
var draft:=Vector4.ZERO
var train_in:=15.
var birds_in:=2.
var cars={}
var interior:=false
var tree:Vector3
var drip:Vector3
var near_edge:=false
var building:=""
var room:=""
var climate:Dictionary
var riding:=false
var span:=0.
var ambience:=1.
var areas=[]
var _vents:Dictionary={}
var ground:=""
var softness:=0.

func setup(parent):mix=parent

func reset():
	areas.clear()
	_vents.clear()
	layers.clear()
	target.clear()
	cars.clear()
	zone="outside"
	interior=false
	riding=false
	scan=0.
	opening=0.
	draft=Vector4.ZERO

func mount():
	for lamp in mix.campus.data.lights:
		if lamp.outdoor:continue
		var pos:=Geo.v(lamp.pos)
		var floor_id:=floori(pos.y/6.)
		if not _vents.has(floor_id):_vents[floor_id]=[]
		_vents[floor_id].append([pos,lamp.room])
	eye=mix.player.camera.global_position
	for k in ["wind","rain","traffic","room","leaves","grass","cicada","night","vent","drip","runoff"]:
		var bus="Outside"
		if k in ["vent","room"]:bus="Ambience"
		if k in ["rain","wind","drip","runoff"]:bus="Weather"
		var s
		if k=="room":
			s=AudioStreamPlayer.new()
			mix.sources.add_child(s)
			s.bus=bus
			s.volume_db=-80.
		else:
			s=mix.spatial(k,bus,eye,105.)
			s.unit_size=32. if k in ["leaves","night","cicada"] else 5.
			# Exterior and weather buses already apply the wall/window low pass.
			s.attenuation_filter_db=0.
			s.attenuation_model=AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		if not OS.has_feature("web"):s.stream=mix.sample(k,"field",true)
		layers[k]=s
		target[k]=0.
	for k in mix.campus.data.places:
		if k.name in ["PLACE_STAIRS","PLACE_COURT","PLACE_GARDEN","PLACE_CORRIDOR","PLACE_ARCADE","PLACE_ROOF","PLACE_MUSIC"]:
			var kind={"PLACE_STAIRS":"stairs","PLACE_COURT":"court","PLACE_GARDEN":"court","PLACE_CORRIDOR":"corridor","PLACE_ARCADE":"eaves","PLACE_ROOF":"outside","PLACE_MUSIC":"music"}[k.name]
			var area=Area3D.new()
			area.collision_layer=0
			area.collision_mask=2
			area.name="Acoustic_"+k.id.validate_node_name()
			area.position=Geo.v(k.point)+Vector3.UP*1.15
			var shape=CollisionShape3D.new()
			shape.shape=BoxShape3D.new()
			var width:float={"court":15.,"stairs":5.,"eaves":4.,"corridor":3.}.get(kind,6.)
			shape.shape.size=Vector3(width,3.1,width)
			area.add_child(shape)
			mix.sources.add_child(area)
			areas.append([area,kind,shape.shape.size*.5])
		if k.name=="PLACE_FIELD":layers.grass.position=Geo.v(k.point)+Vector3.UP*.3
		if k.name=="PLACE_FIELD":layers.grass.unit_size=22.
	if is_instance_valid(mix.campus.lifts):
		for car in mix.campus.lifts.cars.values():
			var motor=mix.spatial("motor","Interaction",car.platform.position)
			motor.stream=mix.sample("motor","foley",true)
			cars[car.id]=[car,car.state,motor]

func _lift(dt:float):
	riding=false
	for data in cars.values():
		var car=data[0]
		var motor=data[2]
		var pos:Vector3=car.platform.position+Vector3.UP*1.85
		if car.passenger(eye):riding=true
		if car.state!=data[1]:
			match car.state_key():
				"LIFT_DOOR_OPENING","LIFT_BLOCKED":mix.shot("lift_open",pos,-4.)
				"LIFT_DOOR_CLOSING":mix.shot("lift_close",pos,-4.)
				"LIFT_ARRIVED":mix.shot("ding",pos,-6.)
			data[1]=car.state
		motor.position=pos+Vector3(0,.43,car.heading)
		var speed:float=car.speed/1.50
		motor.pitch_scale=.65+.48*speed
		if car.moving() and not motor.playing:
			motor.play()
			mix.count("motor")
		if motor.playing:
			var blocked=not riding and not mix.cast(eye,motor.position).is_empty()
			motor.bus="BehindWall" if blocked else "Interaction"
			_smooth(motor,(.18+.55*speed)*(.4 if blocked else 1.) if car.moving() else 0.,dt*9.)

func _classify(p:Vector3,box:Array,where:Array)->String:
	building=where[0]
	room=where[2]
	if riding:return "lift"
	for pair in areas:
		var offset=(eye-pair[0].position).abs()-pair[2]
		if offset.x<=0. and offset.y<=0. and offset.z<=0. and (mix.host.photo.enabled or pair[0].overlaps_body(mix.player)):
			return pair[1]
	# Raked audience seating has real stair treads within the auditorium.
	# Footfalls still reflect the incline while the hall keeps its decay.
	if building in ["Hall","H"] and not mix.surface.exposed(eye):return "hall"
	if building in ["Gym","G"] and not mix.surface.exposed(eye):return "gym"
	if room=="Gazebo":return "eaves"
	if "Roof" in room:return "outside"
	if box.size() and (box[2] in ["step","stair","tread","landing","ramp"] or "Landing" in room or "Stair" in room):return "stairs"
	var covered=not mix.surface.exposed(eye)
	if not covered or building in ["Site","City","Court","Perimeter","Gate","Field","Garden","Tennis","Cycles"]:
		if covered and near_edge:return "eaves"
		if building in ["Field","Tennis"] or p.distance_to(layers.grass.position)<22.:return "field"
		if building in ["Court","Garden"] or span<23.:return "court"
		return "outside"
	if building=="Bridge":return "corridor"
	var school:String=mix.campus.school
	if room in ["E2-000","E2-C"] or (school=="tsukinomori" and building=="M" and room.begins_with("M2")):return "music"
	if room.ends_with("-Hall") or "Corridor" in room or (school=="tsukinomori" and room.ends_with("08")):return "corridor"
	# Haneoka's structural slabs are shared by every room on one floor.
	if span>=13. and narrow<4.2:return "corridor"
	if near_edge and span>=25.:return "eaves"
	return "class"

var narrow:=0.
func probe():
	var c=mix.campus
	var floor_hit=mix.cast(eye,eye+Vector3.DOWN*3.2)
	var p:Vector3=floor_hit.get("position",eye-Vector3.UP*1.5)
	var box:Array=c.collision_info(floor_hit)
	var where:Array=c.location(p) if not box.size() else c.data.rooms[int(box[3])]
	span=0.
	narrow=80.
	near_edge=false
	var best=INF
	for axis in [Vector3.RIGHT,Vector3.FORWARD]:
		var width=0.
		for direction in [axis,-axis]:
			var end=eye+direction*18.
			var hit=mix.cast(eye,end)
			var dist=eye.distance_to(hit.get("position",end))
			width+=dist
			for length in [.6,1.4,2.5,3.8]:
				if length>=best or length>dist:break
				var point=eye+direction*length
				if mix.surface.exposed(point):
					best=length
					drip=point
					near_edge=true
					break
		span=maxf(span,width)
		narrow=minf(narrow,width)
	zone=_classify(p,box,where)
	ground="metal" if riding else mix.surface.finish(p,box)
	var film=mix.surface.water(p,mix.host.atmosphere.weather.current,ground)
	softness=.16 if ground in ["rubber","grass","soil"] else (.08 if ground=="wood" else 0.)
	interior=zone in ["class","music","gym","hall","stairs","corridor","lift"]
	if not film.is_empty() and not interior:ground=film
	opening=0.
	draft.w=0.
	if interior and not riding:
		for key in c.motion.nearby_keys(eye,10.):
			var g=c.motion.groups[key]
			if g.kind!="window" or g.value<.01 or absf(g.center.y-eye.y)>2.:continue
			var wall=mix.cast(eye,g.center.move_toward(eye,.35),1|16)
			if not wall.is_empty() and wall.position.distance_to(g.center)>.7:continue
			var facing:float=absf(g.normal.dot((eye-g.center).normalized()))
			var airflow:float=minf(1.,g.area*g.value)*(.68+.32*facing)*(1.-smoothstep(1.8,10.,eye.distance_to(g.center)))
			if airflow>opening:
				opening=airflow
				draft=Vector4(g.center.x,g.center.y,g.center.z,g.value)
	if zone=="eaves" and not near_edge:
		# Arcades can be wider than the indoor probe. Find the first exposed roof column.
		for direction in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
			for distance_to_edge in range(1,9):
				var edge=eye+direction*distance_to_edge
				if mix.surface.exposed(edge) and mix.cast(eye,edge).is_empty() and distance_to_edge<best:
					near_edge=true
					drip=edge
					best=distance_to_edge
					break
	if near_edge:
		layers.drip.position=drip+Vector3.UP*.47
		layers.runoff.position=drip-Vector3.UP*1.35
	var distance=INF
	for t in mix.surface.trees:
		var d=eye.distance_squared_to(t)
		if d<distance:
			distance=d
			tree=t
	for k in ["leaves","night","cicada"]:
		layers[k].position=tree
	var port:=Vector3(draft.x,draft.y,draft.z)
	if interior and opening>.01:
		for k in ["leaves","night","cicada"]:layers[k].position=port
	for k in ["wind","rain","traffic"]:
		layers[k].position=port if interior and opening>.01 else eye+Vector3.UP*.5
		layers[k].unit_size=maxf(.5,eye.distance_to(layers[k].position))
	var near_lamp=INF
	for band in range(floori((eye.y+.35)/6.),floori((eye.y+6.)/6.)+1):
		for lamp in _vents.get(band,[]):
			var point:Vector3=lamp[0]
			var diff:=point.y-eye.y
			if diff<.35 or diff>6.:continue
			var d:=point.distance_squared_to(eye)
			if d<near_lamp:
				near_lamp=d
				layers.vent.position=point
				if where[2]=="Global" and lamp[1]=="E2-C" and d<25:zone="music"
	var shield=not mix.cast(eye,tree,1|16|64).is_empty()
	ambience=(.29+.67*opening if interior else 1.)*(.72 if shield and opening<.05 else 1.)
	if riding:ambience=.055
	cutoff=lerpf(1180.,16800.,opening) if interior else 19200.
	if interior:
		softness+=(1.-c.motion.air.light)*.21
		cutoff*=.64+.36*c.motion.air.light
	if riding:cutoff=550.
	if zone=="eaves":cutoff=12800.

func _smooth(s,gain:float,w:float):
	if s is AudioStreamPlayer3D:
		# Godot inverse distance can amplify nearby loop beds even at low slider values.
		gain*=clampf(eye.distance_to(s.position)/s.unit_size,.01,1.)
	var v=lerpf(s.volume_linear,gain,minf(w,1.))
	s.volume_linear=maxf(.00001,v)
	if gain>.0005 and not s.playing:s.play(mix.rng.randf()*s.stream.get_length())
	elif gain<=.0005 and v<.0008 and s.playing:s.stop()

func _levels(dt:float):
	var cfg=mix.host.settings
	var weather=mix.host.atmosphere.weather
	climate=weather.current
	var hour:float=cfg.hour
	var day:float=weather.daylight
	var rain:float=climate.rain
	var wind:float=weather.wind.length()
	var summer:bool=cfg.season==1
	var dry=1.-smoothstep(.06,.66,rain)
	var hot=smoothstep(8.,11.,hour)*(1.-smoothstep(16.,18.7,hour)) if summer else 0.
	var out=.36+.67*opening if interior else 1.
	if riding:out=.04
	target.room=.19 if interior else .09
	target.vent=(.22 if zone=="class" else .16) if interior else 0.
	target.traffic=out*(.105+.185*day)*(.72 if zone=="court" else 1.)
	target.wind=out*(.21+.054*minf(12.,wind))*(1.27 if zone=="field" else 1.)
	target.rain=pow(rain,.66)*out*(.77 if zone=="eaves" else 1.02)
	target.leaves=ambience*(.43+.038*minf(9.,wind))*(.34 if cfg.season==3 else 1.)
	target.grass=.56*dry if zone=="field" else 0.
	target.cicada=ambient_pulse()*.58*hot*dry*ambience
	target.night=ambience*(1.-day)*.39*dry if cfg.season!=3 else 0.
	target.drip=(.36*rain+.32*weather.runoff) if near_edge and zone=="eaves" else 0.
	target.runoff=rain*.38 if near_edge and zone=="eaves" else 0.
	train_in-=dt
	birds_in-=dt
	if train_in<=0.:
		train_in=mix.rng.randf_range(66.,155.)
		if hour>5. and hour<23.8:
			# Remote rail sound is a diffuse bed beyond the campus boundary.
			var s=AudioStreamPlayer.new()
			mix.sources.add_child(s)
			s.bus="Outside"
			s.name="Rail"
			if not OS.has_feature("web"):s.stream=mix.sample("train","field")
			s.finished.connect(s.queue_free)
			s.volume_linear=.32*out
			if OS.has_feature("web"):mix.stream_sample("train",s,false)
			else:s.play()
			mix.count("train")
	var train=mix.sources.get_node_or_null("Rail")
	if train:train.volume_linear=lerpf(train.volume_linear,.32*out,minf(1.,dt*3.))
	if birds_in<=0.:
		birds_in=mix.rng.randf_range(11.,26.)+hot*19.
		if day>.3 and rain<.23 and hot<.8:
			var bird=mix.spatial("birds","Outside",layers.cicada.position,100.)
			bird.unit_size=minf(28.,eye.distance_to(tree))
			bird.attenuation_filter_db=0.
			if not OS.has_feature("web"):bird.stream=mix.sample("birds","field")
			bird.volume_linear=ambience*.65
			bird.pitch_scale=mix.rng.randf_range(.89,1.14)
			bird.finished.connect(bird.queue_free)
			if OS.has_feature("web"):mix.stream_sample("birds",bird,false)
			else:bird.play()
			mix.count("birds")

func ambient_pulse()->float:
	return smoothstep(-.91,.12,sin(elapsed*.246)+.33*sin(elapsed*.51))

func _physics_process(dt:float):
	if not is_instance_valid(mix.campus) or mix.host.manager.loading:return
	eye=get_viewport().get_camera_3d().global_position
	elapsed+=dt
	scan-=dt
	_lift(dt)
	if scan<=0.:
		probe()
		scan=.13
	_levels(dt)
	var w=1.-exp(-dt*4.)
	var profile=PROFILES[zone]
	var fx=mix.reverb
	fx.room_size=lerpf(fx.room_size,clampf(profile[0]+(.035*(span/12.-1.) if interior else 0.),.1,.99),w)
	fx.damping=lerpf(fx.damping,minf(.99,profile[2]+softness),w)
	fx.wet=lerpf(fx.wet,profile[1] if mix.host.settings.audio_reverb else 0.,w)
	for filter in mix.filters:filter.cutoff_hz=lerpf(filter.cutoff_hz,cutoff,w)
	for k in layers:
		if OS.has_feature("web") and not layers[k].stream:
			if target[k]>.0005 and Time.get_ticks_msec()>=mix.fetching.get(k,0):
				mix.fetching[k]=9223372036854775807
				mix.stream_sample(k,layers[k],true)
			continue
		_smooth(layers[k],target[k],w)
		if mix.host.settings.audio_debug and layers[k] is AudioStreamPlayer3D and not layers[k].playing:layers[k].get_node("Tag").visible=false
